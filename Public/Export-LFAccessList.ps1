function Export-LFAccessList {
    <#
    .SYNOPSIS
        Maakt de toegangsfiches van een sessie: een CSV voor de leerkracht en een printbare HTML.
    .DESCRIPTION
        Per student en per poort: naam uit de klaslijst, adres, poort, dienst, login,
        wachtwoord en een kant-en-klaar commando (ssh/mstsc).
        - CSV (';' als scheidingsteken, UTF-8 met BOM voor Excel): één rij per poort;
          studenten met status Error staan erin zonder wachtwoord.
        - HTML: één fiche per student (pagina-einde bij afdrukken); studenten met Error
          staan in een lijst bovenaan die niet afgedrukt wordt.
        De bestanden bevatten wachtwoorden: de map output/ staat in .gitignore.
    .PARAMETER Session
        Resultaat van Start-LFLabSession (via de pipeline of als parameter).
    .PARAMETER OutputPath
        Map voor de bestanden. Standaard output/ in de modulemap.
    .PARAMETER Address
        Adres dat studenten gebruiken. Standaard de ComputerName van de host uit de config.
    .PARAMETER UserName
        Login voor alle VM's. Zonder deze parameter: per machine de loginUser uit de
        template, anders root.
    .PARAMETER Force
        Bestaande fiches van dezelfde sessie overschrijven.
    .EXAMPLE
        $s = Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 5
        $s | Export-LFAccessList -Address lab.school.be -Force

        Maakt de fiches opnieuw, met een ander adres voor de studenten.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [pscustomobject]$Session,

        [ValidateNotNullOrEmpty()]
        [string]$OutputPath = (Join-Path $script:LFModuleRoot 'output'),

        [string]$Address,

        [ValidatePattern('^[a-z_][a-z0-9_-]{0,31}$')]
        [string]$UserName,

        [switch]$Force
    )

    process {
        foreach ($property in 'SessionId', 'HostName', 'Template', 'Students') {
            if (-not $Session.PSObject.Properties[$property]) {
                throw "Sessieobject mist '$property'. Gebruik de uitvoer van Start-LFLabSession."
            }
        }

        # Adres voor de studenten: parameter, anders ComputerName uit de config
        if (-not $Address) {
            $hostConfig = (Get-LFConfig).Hosts | Where-Object Name -eq $Session.HostName
            $Address = if ($hostConfig) { $hostConfig.ComputerName } else { $Session.HostName }
        }

        # Dienstnamen (ssh, rdp, ...) uit de template: sleutel "<machine>/<interne poort>"
        # en de login per machine (loginUser)
        $portNames = @{}
        $loginUsers = @{}
        try {
            $template = Get-LFTemplate -Name $Session.Template
            foreach ($machine in @($template.machines)) {
                if ($machine.PSObject.Properties['loginUser'] -and $machine.loginUser) { $loginUsers[$machine.name] = $machine.loginUser }
                if ($machine.PSObject.Properties['ports']) {
                    foreach ($port in @($machine.ports)) { $portNames["$($machine.name)/$($port.internalPort)"] = $port.name }
                }
            }
        }
        catch {
            Write-Verbose "Template '$($Session.Template)' niet gelezen; dienstnamen worden afgeleid."
        }

        # Login: -UserName voor alles, anders loginUser van de machine, anders root
        # ($PSBoundParameters hier lezen: in de scriptblock zijn het die van de scriptblock)
        $hasUserName = $PSBoundParameters.ContainsKey('UserName')
        $getLogin = {
            param($Machine)
            if ($hasUserName) { return $UserName }
            if ($Machine -and $loginUsers.ContainsKey($Machine)) { return $loginUsers[$Machine] }
            'root'
        }

        # 1. Rijen: één per student per poort

        # 1. Rijen: één per student per poort
        $rows = foreach ($student in @($Session.Students)) {
            $name = if ($student.PSObject.Properties['DisplayName'] -and $student.DisplayName) { $student.DisplayName } else { $student.StudentId }
            $note = if ($student.PSObject.Properties['Reason']) { $student.Reason } else { $null }
            $password = ''
            if ($student.Status -ne 'Error' -and $student.PSObject.Properties['Password'] -and $student.Password) {
                $password = [System.Net.NetworkCredential]::new('', $student.Password).Password
            }
            $mappings = @()
            if ($student.PSObject.Properties['Lab'] -and $student.Lab -and $student.Lab.PSObject.Properties['PortMappings']) {
                $mappings = @($student.Lab.PortMappings)
            }

            if ($mappings.Count -eq 0) {
                [pscustomobject]@{
                    StudentId = $student.StudentId; Name = $name; Status = $student.Status
                    Machine = ''; Service = ''; Address = $Address; Port = ''
                    Login = (& $getLogin $null); Password = $password; Command = ''; Note = $note
                }
                continue
            }

            foreach ($m in $mappings) {
                $login = & $getLogin $m.Machine
                $service = $portNames["$($m.Machine)/$($m.InternalPort)"]
                if (-not $service) { $service = "$($m.Protocol)/$($m.InternalPort)".ToLower() }
                $command = switch ([int]$m.InternalPort) {
                    22 { "ssh -p $($m.ExternalPort) $login@$Address" }
                    3389 { "mstsc /v:${Address}:$($m.ExternalPort)" }
                    default { '' }
                }
                [pscustomobject]@{
                    StudentId = $student.StudentId; Name = $name; Status = $student.Status
                    Machine = $m.Machine; Service = $service; Address = $Address; Port = $m.ExternalPort
                    Login = $login; Password = $password; Command = $command; Note = $note
                }
            }
        }
        $rows = @($rows)

        $base = Join-Path $OutputPath "$($Session.SessionId)-toegang"
        $csvPath = "$base.csv"
        $htmlPath = "$base.html"

        if (-not $Force -and ((Test-Path $csvPath) -or (Test-Path $htmlPath))) {
            throw "Toegangsfiches voor sessie '$($Session.SessionId)' bestaan al in '$OutputPath'. Gebruik -Force om te overschrijven."
        }
        if (-not $PSCmdlet.ShouldProcess($OutputPath, "Toegangsfiches voor sessie $($Session.SessionId) schrijven")) { return }

        New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null

        # 2. CSV voor de leerkracht
        $rows | Export-Csv -Path $csvPath -Delimiter ';' -Encoding utf8BOM

        # 3. Printbare HTML: één fiche per student (zonder Error)
        $enc = { param($Text) [System.Net.WebUtility]::HtmlEncode([string]$Text) }

        $cards = foreach ($group in ($rows | Where-Object Status -ne 'Error' | Group-Object StudentId)) {
            $first = $group.Group[0]
            $lines = foreach ($r in $group.Group) {
                if (-not $r.Port) { continue }
                "<tr><td>$(& $enc $r.Machine)</td><td>$(& $enc $r.Service)</td>" +
                "<td><code>$(& $enc $r.Address):$(& $enc $r.Port)</code></td><td><code>$(& $enc $r.Login)</code></td>" +
                "<td><code>$(& $enc $r.Command)</code></td></tr>"
            }
            $warning = if ($first.Status -eq 'Warning') { "<p class=`"warn`">Let op: $(& $enc $first.Note)</p>" } else { '' }

            "<section class=`"card`">" +
            "<h2>$(& $enc $first.Name)</h2>" +
            "<p class=`"meta`">Student: $(& $enc $first.StudentId) &middot; Sessie: $(& $enc $Session.SessionId) &middot; Labo: $(& $enc $Session.Template)</p>" +
            "<table><thead><tr><th>Machine</th><th>Dienst</th><th>Adres</th><th>Login</th><th>Commando</th></tr></thead><tbody>$($lines -join '')</tbody></table>" +
            "<p class=`"cred`">Wachtwoord: <code>$(& $enc $first.Password)</code></p>" +
            $warning +
            "</section>"
        }

        $failed = @($rows | Where-Object Status -eq 'Error' | Group-Object StudentId)
        $summary = if ($failed.Count -gt 0) {
            $items = foreach ($f in $failed) { "<li>$(& $enc $f.Group[0].Name) ($(& $enc $f.Name)): $(& $enc $f.Group[0].Note)</li>" }
            "<div class=`"noprint`"><strong>Niet uitgerold ($($failed.Count)):</strong><ul>$($items -join '')</ul></div>"
        }
        else { '' }

        $html = @(
            '<!DOCTYPE html>'
            '<html lang="nl"><head><meta charset="utf-8">'
            "<title>Toegangsfiches $(& $enc $Session.SessionId)</title>"
            '<style>'
            'body{font-family:"Segoe UI",Arial,sans-serif;margin:2rem;color:#222}'
            '.card{border:1px solid #999;border-radius:8px;padding:1rem 1.5rem;margin-bottom:1.5rem;page-break-inside:avoid}'
            'h2{margin:.2rem 0}.meta{color:#555;font-size:.9rem}'
            'table{border-collapse:collapse;width:100%;margin:.8rem 0}'
            'th,td{border-bottom:1px solid #ddd;text-align:left;padding:.3rem .5rem}'
            'code{font-family:Consolas,monospace}'
            '.cred code{font-size:1.2rem;background:#f2f2f2;padding:.1rem .4rem;border-radius:4px}'
            '.warn{color:#a15c00}'
            '.noprint{background:#fff4e5;border:1px solid #f0b46c;padding:.6rem 1rem;margin-bottom:1.5rem}'
            '@media print{.noprint{display:none}.card{page-break-after:always;border:none}body{margin:0}}'
            '</style></head><body>'
            $summary
            ($cards -join [Environment]::NewLine)
            '</body></html>'
        ) -join [Environment]::NewLine
        Set-Content -Path $htmlPath -Value $html -Encoding utf8

        Write-LFLog -Message "Toegangsfiches sessie $($Session.SessionId): $csvPath, $htmlPath" -Level Info

        [pscustomobject]@{
            SessionId = $Session.SessionId
            CsvPath   = $csvPath
            HtmlPath  = $htmlPath
            Students  = @($cards).Count
        }
    }
}