function Set-LFSessionManifest {
    <#
    .SYNOPSIS
        Schrijft of werkt het sessiemanifest (session.json) bij op de host.
    .DESCRIPTION
        Bestand: <SessionRoot>\<sessie>\session.json met SessionId, Template, Provider,
        HostName, Students, Status, CreatedAt en UpdatedAt. Velden die niet meegegeven
        worden, blijven behouden. Wordt atomair geschreven.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER Status
        Status van de sessie.
    .PARAMETER Template
        Naam van de template.
    .PARAMETER Provider
        Naam van de provider.
    .PARAMETER Students
        Student-id's van de sessie.
    .PARAMETER Credential
        Credential voor de host.
    .EXAMPLE
        Set-LFSessionManifest -HostConfig $h -SessionId S1 -Status Deploying -Template alpine-test -Provider HyperV -Students student01,student02
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [Parameter(Mandatory)]
        [ValidateSet('Deploying', 'Deployed', 'PartiallyDeployed', 'Failed', 'Removing', 'Removed')]
        [string]$Status,
        [string]$Template,
        [string]$Provider,
        [string[]]$Students,
        [pscredential]$Credential
    )

    $plan = @{
        Path      = [System.IO.Path]::Combine($HostConfig.SessionRoot, $SessionId, 'session.json')
        SessionId = $SessionId
        HostName  = $HostConfig.Name
        Status    = $Status
        Template  = $Template
        Provider  = $Provider
        Students  = @($Students | Where-Object { $_ })
    }

    if (-not $PSCmdlet.ShouldProcess($SessionId, "Sessiemanifest op status $Status zetten")) { return }

    Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $ErrorActionPreference = 'Stop'
        $now = (Get-Date).ToString('o')

        $existing = $null
        if (Test-Path -Path $Plan.Path) { $existing = Get-Content -Path $Plan.Path -Raw | ConvertFrom-Json }

        $manifest = [ordered]@{
            SessionId = $Plan.SessionId
            Template  = if ($Plan.Template) { $Plan.Template } elseif ($existing) { $existing.Template } else { $null }
            Provider  = if ($Plan.Provider) { $Plan.Provider } elseif ($existing) { $existing.Provider } else { $null }
            HostName  = $Plan.HostName
            Students  = if (@($Plan.Students).Count -gt 0) { @($Plan.Students) } elseif ($existing) { @($existing.Students) } else { @() }
            Status    = $Plan.Status
            CreatedAt = if ($existing) { $existing.CreatedAt } else { $now }
            UpdatedAt = $now
        }

        New-Item -ItemType Directory -Path (Split-Path $Plan.Path -Parent) -Force | Out-Null
        $tmp = "$($Plan.Path).tmp"
        $manifest | ConvertTo-Json -Depth 5 | Set-Content -Path $tmp -Encoding UTF8
        Move-Item -Path $tmp -Destination $Plan.Path -Force
    }
}