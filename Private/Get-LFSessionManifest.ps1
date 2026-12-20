function Get-LFSessionManifest {
    <#
    .SYNOPSIS
        Leest het sessiemanifest en de studentmanifesten van één of alle sessies op de host.
    .DESCRIPTION
        Met -SessionId: die ene sessie, of niets als ze geen manifest heeft.
        Zonder -SessionId: alle sessies in SessionRoot die een session.json hebben.
        Per sessie: Session (inhoud van session.json) en Students (inhoud van _manifest\*.json).
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie (optioneel).
    .PARAMETER Credential
        Credential voor de host.
    .EXAMPLE
        Get-LFSessionManifest -HostConfig $h -SessionId S1 -Credential $cred
    .EXAMPLE
        Get-LFSessionManifest -HostConfig $h -Credential $cred
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [pscredential]$Credential
    )

    $plan = @{ SessionRoot = $HostConfig.SessionRoot; SessionId = $SessionId }

    Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $dirs = if ($Plan.SessionId) {
            @(Join-Path $Plan.SessionRoot $Plan.SessionId)
        }
        else {
            @(Get-ChildItem -Path $Plan.SessionRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName)
        }

        foreach ($dir in $dirs) {
            $sessionFile = Join-Path $dir 'session.json'
            if (-not (Test-Path -Path $sessionFile)) { continue }

            $session = Get-Content -Path $sessionFile -Raw | ConvertFrom-Json
            $students = @(Get-ChildItem -Path (Join-Path $dir '_manifest') -Filter '*.json' -ErrorAction SilentlyContinue |
                ForEach-Object { Get-Content -Path $_.FullName -Raw | ConvertFrom-Json })

            [pscustomobject]@{ Session = $session; Students = $students }
        }
    }
}