# Pagina Uitrollen (Pode.Web 0.8.3).
# Regel: enkel publieke LabForge-functies (gecontroleerd door Tests/Start-LFGui.Tests.ps1).
# Flow: formulier -> pre-checks (Test-LFHost) -> knop Uitrollen -> Start-LFLabSession als Pode-task.

# Achtergrondtaak: een uitrol duurt minuten, langer dan een webaanvraag mag duren
Add-PodeTask -Name 'LFDeploy' -ScriptBlock {
    param($Request)

    $deployment = (Get-PodeState -Name 'LFDeployments')[$Request.SessionId]
    try {
        $params = @{
            HostName     = $Request.HostName
            TemplateName = $Request.TemplateName
            SessionId    = $Request.SessionId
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
        $ok = @($result.Students | Where-Object Status -eq 'OK').Count
        $deployment.Status = $result.Status
        $deployment.Summary = "$ok/$(@($result.Students).Count) OK"
        $deployment.Message = (@($result.Students | Where-Object Status -ne 'OK' |
                ForEach-Object { "$($_.StudentId): $($_.Reason)" }) -join '; ')
    }
    catch {
        $deployment.Status = 'Fout'
        $deployment.Message = $_.Exception.Message
    }
    finally {
        $deployment.EndedAt = Get-Date
    }
}

$templateNames = @(Get-LFTemplate | ForEach-Object name)
$hostNames = @(Get-PodeState -Name 'LFHosts')

Add-PodeWebPage -Name 'Uitrollen' -Icon 'rocket-launch' -Layouts @(

    New-PodeWebCard -Name 'Nieuwe uitrol' -Content @(
        New-PodeWebText -Value 'Kies een template en host, en geef een aantal studenten op of upload een klaslijst (CSV met kolommen StudentId en Name).'
        New-PodeWebForm -Name 'UitrolForm' -ScriptBlock {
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
                Remove-PodeState -Name 'LFPrecheck' | Out-Null
                Sync-PodeWebTable -Name 'Pre-checks'
                Show-PodeWebToast -Message "Fout: $($_.Exception.Message)"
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
                })

            Invoke-PodeTask -Name 'LFDeploy' -ArgumentList @{ Request = $request } | Out-Null

            # Voor een volgende uitrol moeten de pre-checks opnieuw
            Remove-PodeState -Name 'LFPrecheck' | Out-Null
            Sync-PodeWebTable -Name 'Pre-checks'
            Sync-PodeWebTable -Name 'Uitrollen'
            Show-PodeWebToast -Message "Uitrol van sessie $($request.SessionId) gestart."
        }
    )

    New-PodeWebCard -Name 'Uitrollen' -Content @(
        New-PodeWebTable -Name 'Uitrollen' -AutoRefresh -ScriptBlock {
            $deployments = Get-PodeState -Name 'LFDeployments'
            foreach ($d in @($deployments.Values) | Sort-Object { $_.StartedAt } -Descending) {
                [ordered]@{
                    Sessie    = $d.SessionId
                    Host      = $d.HostName
                    Template  = $d.Template
                    Studenten = $d.Students
                    Status    = $d.Status
                    Resultaat = $d.Summary
                    Gestart   = $d.StartedAt.ToString('HH:mm:ss')
                    Klaar     = if ($d.EndedAt) { $d.EndedAt.ToString('HH:mm:ss') } else { '' }
                    Melding   = $d.Message
                }
            }
        }
    )
)