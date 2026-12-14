function Set-LFStudentManifest {
    <#
    .SYNOPSIS
        Schrijft of werkt het manifest van één student bij op de host.
    .DESCRIPTION
        Bestand: <SessionRoot>\<sessie>\_manifest\<student>.json. Resources worden bijgewerkt
        op Type + Name (upsert); andere resources blijven staan. Het bestand wordt atomair
        geschreven (eerst .tmp, dan hernoemen). Eén bestand per student, zodat parallelle
        uitrol geen schrijfconflicten geeft.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER StudentId
        Id van de student.
    .PARAMETER Status
        Nieuwe status van de student (optioneel).
    .PARAMETER Resources
        Resources met Type, Name, Status (Planned / Created / Removed) en optioneel Id.
    .PARAMETER RequireNew
        Faalt als de student al een actief labo heeft in deze sessie. Begint een nieuw
        manifest als het vorige RolledBack of Removed is.
    .PARAMETER Credential
        Credential voor de host.
    .EXAMPLE
        Set-LFStudentManifest -HostConfig $h -SessionId S1 -StudentId student01 -Status Deploying -Resources $planned -RequireNew
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$StudentId,
        [ValidateSet('Deploying', 'Deployed', 'DeployedWithWarnings', 'RolledBack', 'Removed')][string]$Status,
        [object[]]$Resources = @(),
        [switch]$RequireNew,
        [pscredential]$Credential
    )

    $resourceList = foreach ($r in $Resources) {
        if ($r.Status -notin @('Planned', 'Created', 'Removed')) {
            throw "Ongeldige resourcestatus '$($r.Status)' voor $($r.Type) '$($r.Name)'."
        }
        [pscustomobject]@{
            Type   = $r.Type
            Name   = [string]$r.Name
            Id     = if ($r.PSObject.Properties['Id'] -and $r.Id) { [string]$r.Id } else { $null }
            Status = $r.Status
        }
    }

    $plan = @{
        Path       = [System.IO.Path]::Combine($HostConfig.SessionRoot, $SessionId, '_manifest', "$StudentId.json")
        SessionId  = $SessionId
        StudentId  = $StudentId
        Status     = $Status
        RequireNew = [bool]$RequireNew
        Resources  = @($resourceList)
    }

    if (-not $PSCmdlet.ShouldProcess("$SessionId/$StudentId", 'Manifest bijwerken')) { return }

    Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $ErrorActionPreference = 'Stop'
        $now = (Get-Date).ToString('o')

        $existing = $null
        if (Test-Path -Path $Plan.Path) {
            $existing = Get-Content -Path $Plan.Path -Raw | ConvertFrom-Json
            if ($Plan.RequireNew) {
                if ($existing.Status -notin @('RolledBack', 'Removed')) {
                    throw "Student '$($Plan.StudentId)' heeft al een labo in sessie '$($Plan.SessionId)' (status $($existing.Status))."
                }
                $existing = $null   # vorig labo is weg: nieuw manifest beginnen
            }
        }

        # Upsert op Type + Name
        $resources = [System.Collections.Generic.List[object]]::new()
        if ($existing) { foreach ($r in @($existing.Resources)) { $resources.Add($r) } }
        foreach ($u in $Plan.Resources) {
            $match = $resources | Where-Object { $_.Type -eq $u.Type -and $_.Name -eq $u.Name } | Select-Object -First 1
            if ($match) {
                $match.Status = $u.Status
                if ($u.Id) { $match.Id = $u.Id }
                $match.UpdatedAt = $now
            }
            else {
                $resources.Add([pscustomobject]@{ Type = $u.Type; Name = $u.Name; Id = $u.Id; Status = $u.Status; UpdatedAt = $now })
            }
        }

        $manifest = [ordered]@{
            SessionId = $Plan.SessionId
            StudentId = $Plan.StudentId
            Status    = if ($Plan.Status) { $Plan.Status } elseif ($existing) { $existing.Status } else { 'Deploying' }
            CreatedAt = if ($existing) { $existing.CreatedAt } else { $now }
            UpdatedAt = $now
            Resources = @($resources)
        }

        # Atomair schrijven: eerst .tmp, dan hernoemen
        New-Item -ItemType Directory -Path (Split-Path $Plan.Path -Parent) -Force | Out-Null
        $tmp = "$($Plan.Path).tmp"
        $manifest | ConvertTo-Json -Depth 5 | Set-Content -Path $tmp -Encoding UTF8
        Move-Item -Path $tmp -Destination $Plan.Path -Force
    }
}