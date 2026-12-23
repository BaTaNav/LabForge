function Remove-LFLabSession {
    <#
    .SYNOPSIS
        Ruimt een labosessie volledig op: VM's, schijven, netwerken, manifest en toegangsfiches.
    .DESCRIPTION
        1. Sessie zoeken via het manifest én een scan van de host (Notes-markering), zodat
           ook een sessie zonder manifest (bv. na een crash) opgeruimd kan worden.
        2. Bevestiging vragen (ConfirmImpact High; -WhatIf toont enkel wat zou gebeuren).
        3. Manifest op 'Removing' zetten.
        4. Provider ruimt op: VM's stoppen → verwijderen → schijven → netwerken → achtergebleven
           DHCP-scopes/NAT-mappings. Enkel resources met exact de markering van deze sessie.
        5. Alles weg? Dan worden de sessiemap (met manifest) en de lokale toegangsfiches
           verwijderd en is de sessie-id opnieuw bruikbaar. Bleef er iets staan, dan blijft het
           manifest op 'Removing' staan, zodat opnieuw proberen mogelijk is.
    .PARAMETER HostName
        Naam van de host zoals in de config (Hosts[].Name).
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER Credential
        Credential voor de host. Zonder deze parameter wordt hij uit de vault gehaald.
    .EXAMPLE
        Remove-LFLabSession -HostName LF-HV01 -SessionId DEMO3 -WhatIf

        Toont wat verwijderd zou worden, zonder iets te verwijderen.
    .EXAMPLE
        Remove-LFLabSession -HostName LF-HV01 -SessionId DEMO3

        Ruimt sessie DEMO3 op, na bevestiging.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [Parameter(Mandatory)]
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

    # 1. Manifest + scan
    $manifest = Get-LFSessionManifest -HostConfig $hostConfig -SessionId $SessionId -Credential $Credential |
        Select-Object -First 1
    $scan = @(Invoke-LFProvider -Provider $provider -Operation Get -Parameters @{
            HostConfig = $hostConfig; SessionId = $SessionId; Credential = $Credential
        } | Where-Object SessionId -eq $SessionId)

    if (-not $manifest -and $scan.Count -eq 0) {
        throw "Sessie '$SessionId' niet gevonden op $HostName (geen manifest en geen resources met markering)."
    }

    # 2. Bevestiging / -WhatIf
    $vmCount = @($scan | Where-Object Type -eq 'VM').Count
    $netCount = @($scan | Where-Object Type -eq 'VMSwitch').Count
    $what = "Sessie $SessionId verwijderen ($vmCount VM's, $netCount netwerken, schijven en manifest)"
    if (-not $PSCmdlet.ShouldProcess($HostName, $what)) { return }

    # 3. Manifest op Removing
    if ($manifest) {
        Set-LFSessionManifest -HostConfig $hostConfig -SessionId $SessionId -Status Removing -Credential $Credential
    }

    # 4. Provider ruimt op (bevestiging is al gevraagd)
    $results = @(Invoke-LFProvider -Provider $provider -Operation Remove -Parameters @{
            HostConfig = $hostConfig; SessionId = $SessionId; Credential = $Credential; Manifest = $manifest; Confirm = $false
        })
    $failed = @($results | Where-Object { -not $_.Removed })

    # 5. Sessiemap en toegangsfiches enkel als alles weg is
    if ($failed.Count -eq 0) {
        $sessionDir = [System.IO.Path]::Combine($hostConfig.SessionRoot, $SessionId)
        Invoke-LFHostCommand -HostConfig $hostConfig -Credential $Credential -ArgumentList @{ Dir = $sessionDir } -ScriptBlock {
            param($Plan)
            if (Test-Path -LiteralPath $Plan.Dir) { Remove-Item -LiteralPath $Plan.Dir -Recurse -Force -ErrorAction Stop }
        }
        Get-ChildItem -Path (Join-Path $script:LFModuleRoot 'output') -Filter "$SessionId-toegang.*" -ErrorAction SilentlyContinue |
            Remove-Item -Force

        $status = 'Removed'
        Write-LFLog -Message "Sessie $SessionId verwijderd van ${HostName}: $($results.Count) resources." -Level Info
    }
    else {
        $status = 'PartiallyRemoved'
        $list = ($failed | ForEach-Object { "$($_.Type) $($_.Name): $($_.Error)" }) -join '; '
        Write-LFLog -Message "Sessie ${SessionId}: $($failed.Count) resources niet verwijderd: $list" -Level Warning
    }

    [pscustomobject]@{
        SessionId = $SessionId
        HostName  = $HostName
        Status    = $status
        Removed   = @($results | Where-Object Removed).Count
        Failed    = $failed
        Resources = $results
    }
}