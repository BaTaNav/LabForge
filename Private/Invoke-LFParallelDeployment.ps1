function Invoke-LFParallelDeployment {
    <#
    .SYNOPSIS
        Rolt de labo's van alle studenten parallel uit.
    .DESCRIPTION
        Maakt per student een wachtwoord (New-LFPassword) en rolt daarna de studenten
        parallel uit met ForEach-Object -Parallel en -ThrottleLimit. Elke runspace laadt de
        module en roept Invoke-LFStudentDeployment aan: een fout bij één student stopt de
        rest niet. Resultaat per student in de volgorde van de klaslijst, met het wachtwoord
        als SecureString (voor de toegangsfiches).
        Met -ProgressState schrijft elke runspace de voortgang van zijn student in een
        gesynchroniseerde hashtable (Wachtend -> Bezig -> OK/Error), bv. voor de GUI.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER Provider
        Provider-object (uit Get-LFProvider).
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER Template
        Template-object (uit Get-LFTemplate).
    .PARAMETER Students
        Studenten (uit Import-LFClassList), met minstens StudentId.
    .PARAMETER PortAssignments
        Poorttoewijzing (uit Get-LFPortAssignment).
    .PARAMETER PasswordLength
        Lengte van de wachtwoorden (uit de config).
    .PARAMETER ThrottleLimit
        Maximum aantal studenten tegelijk (uit de config).
    .PARAMETER Credential
        Credential voor de host.
    .PARAMETER ProgressState
        Optioneel: gesynchroniseerde hashtable ([hashtable]::Synchronized(@{})) waarin per
        StudentId de voortgang komt (StudentId, Index, Status, Reason, DurationSeconds).
    .EXAMPLE
        Invoke-LFParallelDeployment -HostConfig $h -Provider $p -SessionId S1 -Template $t -Students $s -PortAssignments $ports -ThrottleLimit 5 -Credential $cred
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][pscustomobject]$Provider,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [Parameter(Mandatory)][pscustomobject]$Template,
        [Parameter(Mandatory)][object[]]$Students,
        [Parameter(Mandatory)][object[]]$PortAssignments,
        [ValidateRange(12, 128)][int]$PasswordLength = 16,
        [ValidateRange(1, 64)][int]$ThrottleLimit = 5,
        [pscredential]$Credential,
        [hashtable]$ProgressState
    )

    # 1. Werk per student voorbereiden (poorten + wachtwoord), vóór er iets aangemaakt wordt
    $jobs = for ($i = 0; $i -lt $Students.Count; $i++) {
        $student = $Students[$i]
        $assignment = $PortAssignments | Where-Object StudentId -eq $student.StudentId
        if (-not $assignment) {
            throw "Geen poorten toegewezen aan student '$($student.StudentId)'."
        }

        # SecureString opbouwen zonder ConvertTo-SecureString -AsPlainText
        $password = [securestring]::new()
        foreach ($char in (New-LFPassword -Length $PasswordLength).ToCharArray()) { $password.AppendChar($char) }
        $password.MakeReadOnly()

        $parameters = @{
            HostConfig = $HostConfig
            SessionId  = $SessionId
            Student    = $student
            Template   = $Template
            Ports      = [int[]]@($assignment.Ports)
            Password   = $password
        }
        if ($Credential) { $parameters.Credential = $Credential }

        [pscustomobject]@{ Index = $i; Parameters = $parameters }
    }

    if (-not $PSCmdlet.ShouldProcess($HostConfig.ComputerName, "$($Students.Count) studenten uitrollen (sessie $SessionId)")) { return }
    # Sessiemanifest op de host, VÓÓR er iets aangemaakt wordt
    Set-LFSessionManifest -HostConfig $HostConfig -SessionId $SessionId -Status Deploying -Template $Template.name `
        -Provider $Provider.name -Students @($Students.StudentId) -Credential $Credential

    # Voortgang: alle studenten op Wachtend
    if ($null -ne $ProgressState) {
        foreach ($job in $jobs) {
            $id = $job.Parameters.Student.StudentId
            $ProgressState[$id] = [pscustomobject]@{
                StudentId = $id; Index = $job.Index; Status = 'Wachtend'; Reason = $null; DurationSeconds = $null
            }
        }
    }

    # 2. Parallel uitrollen; elke runspace laadt de module zelf
    $moduleManifest = Join-Path $script:LFModuleRoot 'LabForge.psd1'
    $providerObject = $Provider

    $results = $jobs | ForEach-Object -ThrottleLimit $ThrottleLimit -Parallel {
        $job = $_
        $progress = $using:ProgressState   # zelfde object (referentie), thread-safe via Synchronized
        $studentId = $job.Parameters.Student.StudentId

        # Elke runspace vervangt enkel het object van zijn eigen student
        if ($null -ne $progress) {
            $progress[$studentId] = [pscustomobject]@{
                StudentId = $studentId; Index = $job.Index; Status = 'Bezig'; Reason = $null; DurationSeconds = $null
            }
        }

        try {
            Import-Module $using:moduleManifest -ErrorAction Stop
            $result = & (Get-Module LabForge) {
                param($p, $prm)
                Invoke-LFStudentDeployment -Provider $p -Parameters $prm
            } $using:providerObject $job.Parameters
        }
        catch {
            $result = [pscustomobject]@{
                StudentId       = $studentId
                Status          = 'Error'
                Reason          = "Runspace: $($_.Exception.Message)"
                Lab             = $null
                DurationSeconds = 0
            }
        }

        if ($null -ne $progress) {
            $progress[$studentId] = [pscustomobject]@{
                StudentId = $studentId; Index = $job.Index; Status = $result.Status
                Reason = $result.Reason; DurationSeconds = $result.DurationSeconds
            }
        }

        $result | Add-Member -NotePropertyMembers @{ Index = $job.Index; Password = $job.Parameters.Password } -PassThru
    }

    # 3. Terug in de volgorde van de klaslijst + loggen (sequentieel, één logbestand)
    $results = @($results | Sort-Object Index |
        Select-Object StudentId, Status, Reason, DurationSeconds, Lab, Password)

    foreach ($r in $results) {
        $level = if ($r.Status -eq 'OK') { 'Info' } else { 'Warning' }
        $message = "Uitrol $SessionId/$($r.StudentId): $($r.Status) ($($r.DurationSeconds) s)"
        if ($r.Reason) { $message += " - $($r.Reason)" }
        Write-LFLog -Message $message -Level $level
    }

    $ok = @($results | Where-Object Status -eq 'OK').Count
    Write-LFLog -Message "Uitrol $SessionId klaar: $ok/$($results.Count) OK." -Level Info

    # Eindstatus van de sessie
    $failed = @($results | Where-Object Status -eq 'Error').Count
    $sessionStatus = if ($failed -eq 0) { 'Deployed' } elseif ($failed -eq $results.Count) { 'Failed' } else { 'PartiallyDeployed' }
    Set-LFSessionManifest -HostConfig $HostConfig -SessionId $SessionId -Status $sessionStatus -Credential $Credential

    $results
}