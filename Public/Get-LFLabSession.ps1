function Get-LFLabSession {
    <#
    .SYNOPSIS
        Toont de sessies op een host, of de status per student en VM van één sessie.
    .DESCRIPTION
        Combineert het sessiemanifest met een scan van de host (Notes-markering):
        - Zonder -SessionId: alle sessies, ook sessies zonder manifest (bv. na een crash).
        - Met -SessionId: per student de status:
            Running     alle VM's draaien
            Stopped     geen enkele VM draait
            Partial     een deel van de VM's draait
            RolledBack  uitrol mislukt en opgeruimd
            Error       een VM uit het manifest ontbreekt, of de student heeft geen VM's
    .PARAMETER HostName
        Naam van de host zoals in de config (Hosts[].Name).
    .PARAMETER SessionId
        Id van de sessie (optioneel).
    .PARAMETER Credential
        Credential voor de host. Zonder deze parameter wordt hij uit de vault gehaald.
    .EXAMPLE
        Get-LFLabSession -HostName LF-HV01

        Toont alle sessies op LF-HV01.
    .EXAMPLE
        (Get-LFLabSession -HostName LF-HV01 -SessionId DEMO1).Students | Format-Table

        Toont de status per student van sessie DEMO1.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [ValidatePattern('^[A-Za-z0-9-]{1,20}$')]
        [string]$SessionId,

        [pscredential]$Credential
    )

    $config = Get-LFConfig
    $hostConfig = $config.Hosts | Where-Object Name -eq $HostName
    if (-not $hostConfig) {
        throw "Host '$HostName' niet gevonden in de config. Beschikbaar: $($config.Hosts.Name -join ', ')"
    }

    $isLocal = $hostConfig.ComputerName -in @('localhost', '.', $env:COMPUTERNAME)
    if (-not $isLocal -and -not $Credential) {
        $Credential = Get-LFHostCredential -HostName $hostConfig.Name -VaultName $config.SecretVault
    }

    $provider = Get-LFProvider -Name $hostConfig.Provider

    # Manifest + scan van de host
    $manifestArgs = @{ HostConfig = $hostConfig; Credential = $Credential }
    if ($SessionId) { $manifestArgs.SessionId = $SessionId }
    $manifests = @(Get-LFSessionManifest @manifestArgs | Where-Object { $_ })

    $scanSession = if ($SessionId) { $SessionId } else { '*' }
    $resources = @(Invoke-LFProvider -Provider $provider -Operation Get -Parameters @{
            HostConfig = $hostConfig; SessionId = $scanSession; Credential = $Credential
        })
        $vms = @($resources | Where-Object Type -eq 'VM')
    # Niet blind vertrouwen op de provider: enkel VM's van de gevraagde sessie
    if ($SessionId) { $vms = @($vms | Where-Object SessionId -eq $SessionId) }

    # Overzicht van alle sessies
    if (-not $SessionId) {
        $ids = @(@($manifests | ForEach-Object { $_.Session.SessionId }) + @($vms | ForEach-Object SessionId) |
        Where-Object { $_ } | Sort-Object -Unique)
        foreach ($id in $ids) {
            $m = $manifests | Where-Object { $_.Session.SessionId -eq $id }
            $sessionVms = @($vms | Where-Object SessionId -eq $id)
            [pscustomobject]@{
                SessionId = $id
                Template  = if ($m) { $m.Session.Template } else { $null }
                Status    = if ($m) { $m.Session.Status } else { 'Geen manifest' }
                Students  = if ($m) { @($m.Session.Students).Count } else { @($sessionVms | ForEach-Object StudentId | Sort-Object -Unique).Count }
                VMs       = $sessionVms.Count
                Running   = @($sessionVms | Where-Object State -eq 'Running').Count
                CreatedAt = if ($m) { $m.Session.CreatedAt } else { $null }
            }
        }
        return
    }

    # Detail van één sessie
    $m = $manifests | Select-Object -First 1
    if (-not $m -and $vms.Count -eq 0) {
        throw "Sessie '$SessionId' niet gevonden op $HostName (geen manifest en geen VM's met markering)."
    }

    $studentIds = @(@(
            if ($m) {
                $m.Session.Students
                $m.Students | ForEach-Object StudentId
            }
            $vms | ForEach-Object StudentId
        ) | Where-Object { $_ } | Sort-Object -Unique)

    $students = foreach ($studentId in $studentIds) {
        $sm = if ($m) { $m.Students | Where-Object StudentId -eq $studentId } else { $null }
        $actual = @($vms | Where-Object StudentId -eq $studentId)
        $expected = if ($sm) {
            @($sm.Resources | Where-Object { $_.Type -eq 'VM' -and $_.Status -eq 'Created' } | ForEach-Object Name)
        }
        else { @() }
        $actualNames = @($actual | ForEach-Object Name)
        $missing = @($expected | Where-Object { $_ -notin $actualNames })
        $running = @($actual | Where-Object State -eq 'Running').Count

        $status, $reason = if ($sm -and $sm.Status -eq 'RolledBack' -and $actual.Count -eq 0) {
            'RolledBack', $null
        }
        elseif ($missing.Count -gt 0) {
            'Error', "VM ontbreekt: $($missing -join ', ')"
        }
        elseif ($actual.Count -eq 0) {
            'Error', "Geen VM's gevonden"
        }
        elseif ($running -eq $actual.Count) {
            'Running', $null
        }
        elseif ($running -eq 0) {
            'Stopped', $null
        }
        else {
            'Partial', "$running van $($actual.Count) VM's draaien"
        }

        [pscustomobject]@{
            StudentId      = $studentId
            Status         = $status
            ManifestStatus = if ($sm) { $sm.Status } else { 'Geen manifest' }
            Machines       = ($actual | ForEach-Object {
                $ip = "$($_.IPAddress)".Trim()
                "$($_.Name): $($_.State)$(if ($ip) { " ($ip)" })"
                }) -join '; '
            Reason         = $reason
            VMs            = $actual
        }
    }

    [pscustomobject]@{
        SessionId = $SessionId
        HostName  = $HostName
        Template  = if ($m) { $m.Session.Template } else { $null }
        Status    = if ($m) { $m.Session.Status } else { 'Geen manifest' }
        Students  = @($students)
    }
}