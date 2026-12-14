function Get-LFSessionManifest {
    <#
    .SYNOPSIS
        Leest het sessiemanifest en alle studentmanifesten van een sessie op de host.
    .DESCRIPTION
        Geeft een object met Session (inhoud van session.json) en Students (inhoud van
        _manifest\*.json), of $null als de sessie geen manifest heeft.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER Credential
        Credential voor de host.
    .EXAMPLE
        Get-LFSessionManifest -HostConfig $h -SessionId S1 -Credential $cred
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [pscredential]$Credential
    )

    $plan = @{ SessionDir = [System.IO.Path]::Combine($HostConfig.SessionRoot, $SessionId) }

    Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $sessionFile = Join-Path $Plan.SessionDir 'session.json'
        if (-not (Test-Path -Path $sessionFile)) { return $null }

        $session = Get-Content -Path $sessionFile -Raw | ConvertFrom-Json
        $students = @(Get-ChildItem -Path (Join-Path $Plan.SessionDir '_manifest') -Filter '*.json' -ErrorAction SilentlyContinue |
            ForEach-Object { Get-Content -Path $_.FullName -Raw | ConvertFrom-Json })

        [pscustomobject]@{ Session = $session; Students = $students }
    }
}