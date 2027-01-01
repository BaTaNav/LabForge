# Pagina Uitrollen (Pode.Web 0.8.3).
# Regel: enkel publieke LabForge-functies (gecontroleerd door Tests/Start-LFGui.Tests.ps1).
# Flow: formulier -> pre-checks (Test-LFHost) -> Uitrollen -> Start-LFLabSession als Pode-task,
# met voortgang per student via -ProgressState.

# Achtergrondtaak: een uitrol duurt minuten, langer dan een webaanvraag mag duren
Add-PodeTask -Name 'LFDeploy' -ScriptBlock {
    param($Request)

    $deployment = (Get-PodeState -Name 'LFDeployments')[$Request.SessionId]
    try {
        $params = @{
            HostName      = $Request.HostName
            TemplateName  = $Request.TemplateName
            SessionId     = $Request.SessionId
            ProgressState = $deployment.Progress
        }
        $credential = (Get-PodeState -Name 'LFCredentials')[$Request.HostName]
        if ($credential) { $params.Credential = $credential }
        if ($Request.ClassListPath) {
            $params.ClassListPath = $Request.ClassListPath
            $params.Delimiter = $Request.Delimiter
        }
        else {
            $params.StudentCount = $Request.StudentCount
        }

        $result = Start-LFLabSession @params
        $all = @($result.Students)
        $failed = @($all | Where-Object Status -ne 'OK')
        $deployment.Status = $result.Status
        $deployment.Summary = "$($all.Count - $failed.Count)/$($all.Count) OK"
        # Paden van de toegangsfiches (gemaakt door Start-LFLabSession) voor de download
        if ($result.AccessList) {
            $deployment.AccessList = @{
                csv  = $result.AccessList.CsvPath
                html = $result.AccessList.HtmlPath
            }
        }
        $deployment.Message = (@($failed | ForEach-Object {
                    "$($_.StudentId): $(ConvertTo-LFErrorMessage -InputObject $_.Reason -MaxLength 120)"
                }) -join '; ')
    }
    catch {
        $deployment.Status = 'Fout'
        $deployment.Message = ConvertTo-LFErrorMessage -InputObject $_
        Write-PodeErrorLog -ErrorRecord $_
    }
    finally {
        $deployment.EndedAt = Get-Date
    }
}

# Download van de toegangsfiches. Enkel bestanden van uitrollen uit deze GUI-sessie:
# het pad komt uit de state, nooit uit de URL (geen path traversal).
Add-PodeRoute -Method Get -Path '/toegang/:sessie/:type' -ScriptBlock {
    $sessionId = $WebEvent.Parameters['sessie']
    $type = "$($WebEvent.Parameters['type'])".ToLower()
    $deployment = (Get-PodeState -Name 'LFDeployments')[$sessionId]

    if ($type -notin @('csv', 'html') -or -not $deployment -or -not $deployment.AccessList) {
        Set-PodeResponseStatus -Code 404
        return
    }
    $path = $deployment.AccessList[$type]
    if (-not $path -or -not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Set-PodeResponseStatus -Code 404
        return
    }
    Set-PodeResponseAttachment -Path $path
}

$templateNames = @(Get-LFTemplate | ForEach-Object name)
$hostNames = @(Get-PodeState -Name 'LFHosts')

Add-PodeWebPage -Name 'Uitrollen' -Icon 'rocket-launch' -Layouts @(

    New-PodeWebCard -Name 'Nieuwe uitrol' -Content @(
        New-PodeWebText -Value 'Kies een template en host, en geef een aantal studenten op of upload een klaslijst (CSV met kolommen StudentId en Name).'
        New-PodeWebForm -Name 'UitrolForm' -SubmitText 'Pre-checks uitvoeren' -ScriptBlock {
            $data = $WebEvent.Data
            try {
                # Sessie-id: opgegeven of automatisch
                $sessionId = "$($data['SessieId'])".Trim()
                if (-not $sessionId) { $sessionId = 'S{0:yyyyMMdd-HHmmss}' -f (Get-Date) }
                if ($sessionId -notmatch '^[A-Za-z0-9-]{1,20}$') {
                    throw 'Sessie-id: enkel letters, cijfers en -, max. 20 tekens.'
                }

                $request = @{
                    HostName      = $data['Host']
                    TemplateName  = $data['Template']
                    SessionId     = $sessionId
                    StudentCount  = 0
                    ClassListPath = $null
                    Delimiter     = $data['Scheidingsteken']
                }

                # Klaslijst (CSV) of aantal studenten
                if (-not [string]::IsNullOrWhiteSpace($data['Klaslijst'])) {
                    $dir = Join-Path ([System.IO.Path]::GetTempPath()) "LabForge\$([guid]::NewGuid())"
                    New-Item -ItemType Directory -Path $dir -Force | Out-Null
                    Save-PodeRequestFile -Key 'Klaslijst' -Path $dir
                    $request.ClassListPath = Join-Path $dir $data['Klaslijst']
                    $students = @(Import-LFClassList -Path $request.ClassListPath -Delimiter $request.Delimiter)
                }
                else {
                    $count = 0
                    if (-not [int]::TryParse("$($data['Aantal'])", [ref]$count) -or $count -lt 1 -or $count -gt 1000) {
                        throw 'Geef een aantal studenten tussen 1 en 1000, of upload een klaslijst.'
                    }
                    $request.StudentCount = $count
                    $students = @(Import-LFClassList -Count $count)
                }

                # Pre-checks
                $template = Get-LFTemplate -Name $request.TemplateName
                $credential = (Get-PodeState -Name 'LFCredentials')[$request.HostName]
                $testParams = @{ HostName = $request.HostName; Template = $template; StudentCount = $students.Count }
                if ($credential) { $testParams.Credential = $credential }
                $check = Test-LFHost @testParams

                Set-PodeState -Name 'LFPrecheck' -Value @{
                    Passed   = $check.Passed
                    Checks   = @($check.Checks)
                    Request  = $request
                    Students = $students.Count
                } | Out-Null
                Sync-PodeWebTable -Name 'Pre-checks'

                if ($check.Passed) {
                    Show-PodeWebToast -Message "Pre-checks geslaagd voor $($students.Count) studenten. Klik op Uitrollen."
                }
                else {
                    Show-PodeWebToast -Message 'Pre-checks mislukt: bekijk de tabel.'
                }
            }
            catch {
                Write-PodeErrorLog -ErrorRecord $_
                Remove-PodeState -Name 'LFPrecheck' | Out-Null
                Sync-PodeWebTable -Name 'Pre-checks'
                Show-PodeWebToast -Message "Fout: $(ConvertTo-LFErrorMessage -InputObject $_)"
            }
        } -Content @(
            New-PodeWebSelect -Name 'Template' -Options $templateNames
            New-PodeWebSelect -Name 'Host' -Options $hostNames
            New-PodeWebTextbox -Name 'Aantal' -Type Number -Placeholder 'Aantal studenten (of upload een klaslijst)'
            New-PodeWebFileUpload -Name 'Klaslijst' -Accept '.csv'
            New-PodeWebSelect -Name 'Scheidingsteken' -Options ',', ';'
            New-PodeWebTextbox -Name 'SessieId' -Placeholder 'Sessie-id (leeg = automatisch)'
        )
    )

    New-PodeWebCard -Name 'Pre-checks' -Content @(
        New-PodeWebTable -Name 'Pre-checks' -ScriptBlock {
            $precheck = Get-PodeState -Name 'LFPrecheck'
            if ($precheck) {
                foreach ($c in $precheck.Checks) {
                    [ordered]@{ Check = $c.Name; Status = $c.Status; Melding = $c.Message }
                }
            }
        }
        New-PodeWebButton -Name 'Uitrollen' -ScriptBlock {
            $precheck = Get-PodeState -Name 'LFPrecheck'
            if (-not $precheck -or -not $precheck.Passed) {
                Show-PodeWebToast -Message 'Voer eerst pre-checks uit die slagen.'
                return
            }

            $request = $precheck.Request
            $deployments = Get-PodeState -Name 'LFDeployments'
            if ($deployments.ContainsKey($request.SessionId) -and $deployments[$request.SessionId].Status -eq 'Bezig') {
                Show-PodeWebToast -Message "Sessie $($request.SessionId) wordt al uitgerold."
                return
            }

            $deployments[$request.SessionId] = [hashtable]::Synchronized(@{
                    SessionId = $request.SessionId
                    HostName  = $request.HostName
                    Template  = $request.TemplateName
                    Students  = $precheck.Students
                    Status    = 'Bezig'
                    Summary   = $null
                    Message   = $null
                    StartedAt = Get-Date
                    EndedAt   = $null
                    AccessList = $null   # paden toegangsfiches, ingevuld na de uitrol
                    Progress  = [hashtable]::Synchronized(@{})   # gevuld door Start-LFLabSession
                })

            Invoke-PodeTask -Name 'LFDeploy' -ArgumentList @{ Request = $request } | Out-Null

            # Voor een volgende uitrol moeten de pre-checks opnieuw
            Remove-PodeState -Name 'LFPrecheck' | Out-Null
            Sync-PodeWebTable -Name 'Pre-checks'
            Sync-PodeWebTable -Name 'Uitrollen'
            Sync-PodeWebTable -Name 'Studenten'
            Show-PodeWebToast -Message "Uitrol van sessie $($request.SessionId) gestart."
        }
    )

    New-PodeWebCard -Name 'Uitrollen' -Content @(
        # Ververst beide tabellen elke 10 seconden
        New-PodeWebTimer -Name 'Verversen' -Interval 10 -ScriptBlock {
            Sync-PodeWebTable -Name 'Uitrollen'
            Sync-PodeWebTable -Name 'Studenten'
        }
        New-PodeWebTable -Name 'Uitrollen' -ScriptBlock {
            $deployments = Get-PodeState -Name 'LFDeployments'
            foreach ($d in @($deployments.Values) | Sort-Object { $_.StartedAt } -Descending) {
                # Kopie van de voortgang, onder lock (de runspaces schrijven tegelijk)
                $progress = $d.Progress
                [System.Threading.Monitor]::Enter($progress.SyncRoot)
                try { $items = @($progress.Values) } finally { [System.Threading.Monitor]::Exit($progress.SyncRoot) }

                $total = [int]$d.Students
                $done = @($items | Where-Object { $_.Status -notin @('Wachtend', 'Bezig') }).Count
                $filled = [int][math]::Floor(10 * $done / [math]::Max($total, 1))

                [ordered]@{
                    Sessie    = $d.SessionId
                    Host      = $d.HostName
                    Template  = $d.Template
                    Status    = $d.Status
                    Voortgang = ('■' * $filled) + ('□' * (10 - $filled)) + " $done/$total"
                    Resultaat = $d.Summary
                    Gestart   = $d.StartedAt.ToString('HH:mm:ss')
                    Klaar     = if ($d.EndedAt) { $d.EndedAt.ToString('HH:mm:ss') } else { '' }
                    Fiches    = if ($d.AccessList) { 'Ja' } else { '' }
                    Melding   = $d.Message
                }
            }
        }
    )


    New-PodeWebCard -Name 'Toegangsfiches downloaden' -Content @(
        New-PodeWebText -Value 'Beschikbaar na een uitrol vanuit deze GUI (kolom Fiches = Ja). De bestanden bevatten wachtwoorden: deel ze enkel met de studenten zelf.'
        New-PodeWebForm -Name 'DownloadForm' -ScriptBlock {
            $sessionId = "$($WebEvent.Data['SessieId'])".Trim()
            $type = "$($WebEvent.Data['Bestand'])".ToLower()
            $deployment = (Get-PodeState -Name 'LFDeployments')[$sessionId]

            if (-not $deployment) {
                Show-PodeWebToast -Message "Geen uitrol '$sessionId' gevonden in deze GUI."
                return
            }
            if (-not $deployment.AccessList) {
                Show-PodeWebToast -Message "Geen toegangsfiches voor sessie $sessionId (uitrol nog bezig, mislukt of al opgeruimd)."
                return
            }
            Move-PodeWebUrl -Url "/toegang/$sessionId/$type"
        } -Content @(
            New-PodeWebTextbox -Name 'SessieId' -Placeholder 'Sessie-id'
            New-PodeWebSelect -Name 'Bestand' -Options 'HTML', 'CSV'
        )
    )

    New-PodeWebCard -Name 'Voortgang per student' -Content @(
        New-PodeWebTable -Name 'Studenten' -ScriptBlock {
            $statusText = @{ Wachtend = 'Wachtend'; Bezig = 'Bezig...'; OK = 'OK'; Error = 'Fout'; RolledBack = 'Fout (opgeruimd)' }
            $deployments = Get-PodeState -Name 'LFDeployments'
            foreach ($d in @($deployments.Values) | Sort-Object { $_.StartedAt } -Descending) {
                $progress = $d.Progress
                [System.Threading.Monitor]::Enter($progress.SyncRoot)
                try { $items = @($progress.Values) } finally { [System.Threading.Monitor]::Exit($progress.SyncRoot) }

                foreach ($p in $items | Sort-Object Index) {
                    $status = "$($p.Status)"
                    [ordered]@{
                        Sessie  = $d.SessionId
                        Student = $p.StudentId
                        Status  = if ($statusText.ContainsKey($status)) { $statusText[$status] } else { $status }
                        Duur    = if ($null -ne $p.DurationSeconds) { "$([math]::Round($p.DurationSeconds)) s" } else { '' }
                        Melding = if ($p.Reason) { ConvertTo-LFErrorMessage -InputObject $p.Reason -MaxLength 150 } else { '' }
                    }
                }
            }
        }
    )
)