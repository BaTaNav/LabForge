function Start-LFLabSession {
    <#
    .SYNOPSIS
        Rolt een labosessie uit: identieke labo's per student op een host.
    .DESCRIPTION
        Hoofdcommando van LabForge, volledig bruikbaar zonder GUI. Stappen:
        1. Config, host en template inlezen (template wordt gevalideerd).
        2. Klaslijst inlezen uit CSV, of N studenten genereren.
        3. Provider bepalen en host-credential uit de vault halen.
        4. Controleren dat de sessie-id nog niet bestaat op de host.
        5. Pre-checks op de host (Test-LFHost); bij een fout stopt de uitrol.
        6. Unieke poorten toewijzen, zonder poorten die op de host al in gebruik zijn.
        7. Parallelle uitrol per student (met sessiemanifest en rollback per student).
        8. Toegangsfiches (CSV + HTML) via Export-LFAccessList.
        Ondersteunt -WhatIf: stap 1-6 worden uitgevoerd, er wordt niets aangemaakt.
    .PARAMETER HostName
        Naam van de host zoals in de config (Hosts[].Name).
    .PARAMETER TemplateName
        Naam van de template (bestandsnaam zonder .json).
    .PARAMETER ClassListPath
        Pad naar de klaslijst (CSV met kolommen StudentId en Name).
    .PARAMETER Delimiter
        Scheidingsteken van de CSV: ',' (standaard) of ';' (Excel met Belgische instellingen).
    .PARAMETER StudentCount
        Aantal studenten (1-1000), als er geen klaslijst is. Genereert student01..N.
    .PARAMETER SessionId
        Id van de sessie (letters, cijfers, koppelteken; max. 20). Standaard S<datum>-<tijd>.
    .PARAMETER Credential
        Credential voor de host. Zonder deze parameter wordt hij uit de vault gehaald.
    .PARAMETER ProgressState
        Optioneel: gesynchroniseerde hashtable ([hashtable]::Synchronized(@{})) die per student
        de voortgang bijhoudt (Wachtend, Bezig, OK, Error). Gebruikt door de GUI.
    .EXAMPLE
        Start-LFLabSession -HostName LF-HV01 -TemplateName ethical-hacking -StudentCount 10

        Rolt 10 labo's uit (student01..student10) met de template ethical-hacking.
    .EXAMPLE
        Start-LFLabSession -HostName LF-HV01 -TemplateName ethical-hacking -ClassListPath .\klas.csv -Delimiter ';' -SessionId EH-3A

        Rolt een labo uit per student uit de klaslijst, met sessie-id EH-3A.
    .EXAMPLE
        Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 5 -WhatIf

        Voert de pre-checks uit en toont wat er zou gebeuren, zonder iets aan te maken.
    #>
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'FromCount')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [Parameter(Mandatory)]
        [ValidatePattern('^[a-z0-9-]{1,30}$')]
        [string]$TemplateName,

        [Parameter(Mandatory, ParameterSetName = 'FromCsv')]
        [ValidateScript({ Test-Path -Path $_ -PathType Leaf })]
        [string]$ClassListPath,

        [Parameter(ParameterSetName = 'FromCsv')]
        [ValidateSet(',', ';')]
        [string]$Delimiter = ',',

        [Parameter(Mandatory, ParameterSetName = 'FromCount')]
        [ValidateRange(1, 1000)]
        [int]$StudentCount,

        [ValidatePattern('^[A-Za-z0-9-]{1,20}$')]
        [string]$SessionId = ('S{0:yyyyMMdd-HHmmss}' -f (Get-Date)),

        [pscredential]$Credential,

        [hashtable]$ProgressState
    )

    # 1. Config, host en template
    $config = Get-LFConfig
    $hostConfig = $config.Hosts | Where-Object Name -eq $HostName
    if (-not $hostConfig) {
        throw "Host '$HostName' niet gevonden in de config. Beschikbaar: $($config.Hosts.Name -join ', ')"
    }
    $template = Get-LFTemplate -Name $TemplateName

    # 2. Klaslijst
    $students = @(if ($PSCmdlet.ParameterSetName -eq 'FromCsv') {
            Import-LFClassList -Path $ClassListPath -Delimiter $Delimiter
        }
        else {
            Import-LFClassList -Count $StudentCount
        })

    # 3. Provider en credential
    $providerName = Resolve-LFProviderName -Template $template -HostConfig $hostConfig
    $provider = Get-LFProvider -Name $providerName

    $isLocal = $hostConfig.ComputerName -in @('localhost', '.', $env:COMPUTERNAME)
    if (-not $isLocal -and -not $Credential) {
        $Credential = Get-LFHostCredential -HostName $hostConfig.Name -VaultName $config.SecretVault
    }

    Write-LFLog -Message "Sessie ${SessionId}: $($students.Count) studenten, template $TemplateName, host $HostName." -Level Info

    # 4. Sessie-id mag nog niet bestaan
    $existing = Get-LFSessionManifest -HostConfig $hostConfig -SessionId $SessionId -Credential $Credential
    if ($existing) {
        throw "Sessie '$SessionId' bestaat al op $HostName (status $($existing.Session.Status)). Kies een andere sessie-id of ruim eerst op."
    }

    # 5. Pre-checks (zonder poorten: eerst zien welke poorten al in gebruik zijn)
    $precheck = Test-LFHost -HostName $HostName -Template $template -StudentCount $students.Count `
        -Credential $Credential -Config $config
    if (-not $precheck.Passed) {
        $failed = @($precheck.Checks | Where-Object Status -eq 'Error' | ForEach-Object { "$($_.Name): $($_.Message)" })
        throw "Pre-checks op $HostName mislukt:$([Environment]::NewLine) - " + ($failed -join "$([Environment]::NewLine) - ")
    }

    # 6. Poorten: per student zoveel als de template vraagt, zonder poorten die al in gebruik zijn
    $portsPerStudent = 0
    foreach ($machine in @($template.machines)) {
        if ($machine.PSObject.Properties['ports']) { $portsPerStudent += @($machine.ports).Count }
    }
    $portAssignments = if ($portsPerStudent -gt 0) {
        @(Get-LFPortAssignment -StudentId @($students.StudentId) -RangeStart $config.Ports.Start -RangeEnd $config.Ports.End `
                -PortsPerStudent $portsPerStudent -ExcludePort ([int[]]@($precheck.UsedPorts)))
    }
    else {
        @($students | ForEach-Object { [pscustomobject]@{ StudentId = $_.StudentId; Ports = [int[]]@() } })
    }

    # 7. -WhatIf: hier stoppen
    $what = "Sessie $SessionId uitrollen: $($students.Count) studenten met template $TemplateName"
    if (-not $PSCmdlet.ShouldProcess($HostName, $what)) { return }

    # 8. Parallelle uitrol
    $results = @(Invoke-LFParallelDeployment -HostConfig $hostConfig -Provider $provider -SessionId $SessionId `
            -Template $template -Students $students -PortAssignments $portAssignments `
            -PasswordLength $config.PasswordLength -ThrottleLimit $config.ThrottleLimit -Credential $Credential `
            -ProgressState $ProgressState)
    # Naam uit de klaslijst toevoegen (voor de toegangsfiches)
    foreach ($r in $results) {
        $student = $students | Where-Object StudentId -eq $r.StudentId
        $r | Add-Member -NotePropertyName DisplayName -NotePropertyValue $student.DisplayName -Force
    }

    $failedCount = @($results | Where-Object Status -eq 'Error').Count
    $status = if ($failedCount -eq 0) { 'Deployed' } elseif ($failedCount -eq $results.Count) { 'Failed' } else { 'PartiallyDeployed' }

        $session = [pscustomobject]@{
        SessionId  = $SessionId
        HostName   = $HostName
        Template   = $TemplateName
        Status     = $status
        Students   = $results
        AccessList = $null
    }

    # 9. Toegangsfiches (lukt dit niet, dan blijft de uitrol geldig)
    if (@($results | Where-Object Status -ne 'Error').Count -gt 0) {
        try { $session.AccessList = Export-LFAccessList -Session $session }
        catch { Write-Warning "Toegangsfiches konden niet geschreven worden: $($_.Exception.Message)" }
    }

    $session
}