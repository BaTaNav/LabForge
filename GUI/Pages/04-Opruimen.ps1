# Pagina Opruimen (Pode.Web 0.8.3).
# Regel: enkel publieke LabForge-functies (gecontroleerd door Tests/Start-LFGui.Tests.ps1).
# Flow: sessie controleren (Get-LFLabSession) -> lijst tonen van wat verwijderd wordt ->
# knop Definitief opruimen -> Remove-LFLabSession als Pode-task.
# De bevestiging gebeurt in de GUI; daarom -Confirm:$false op Remove-LFLabSession.

# Achtergrondtaak: opruimen van veel VM's duurt langer dan een webaanvraag mag duren
Add-PodeTask -Name 'LFRemove' -ScriptBlock {
    param($Request)

    $removal = (Get-PodeState -Name 'LFRemovals')[$Request.SessionId]
    try {
        $params = @{
            HostName  = $Request.HostName
            SessionId = $Request.SessionId
            Confirm   = $false
        }
        $credential = (Get-PodeState -Name 'LFCredentials')[$Request.HostName]
        if ($credential) { $params.Credential = $credential }

        $result = Remove-LFLabSession @params
        $removal.Status = $result.Status
        $removal.Summary = "$($result.Removed) verwijderd, $(@($result.Failed).Count) mislukt"
        $removal.Message = (@($result.Failed | ForEach-Object {
                    "$($_.Type) $($_.Name): $(ConvertTo-LFErrorMessage -InputObject $_.Error -MaxLength 120)"
                }) -join '; ')

        # Toegangsfiches zijn mee verwijderd: download op de pagina Uitrollen uitschakelen
        if ($result.Status -eq 'Removed') {
            $deployment = (Get-PodeState -Name 'LFDeployments')[$Request.SessionId]
            if ($deployment) {
                $deployment.AccessList = $null
                $deployment.Status = 'Opgeruimd'
            }
        }
    }
    catch {
        $removal.Status = 'Fout'
        $removal.Message = ConvertTo-LFErrorMessage -InputObject $_
        Write-PodeErrorLog -ErrorRecord $_
    }
    finally {
        $removal.EndedAt = Get-Date
    }
}

$hostNames = @(Get-PodeState -Name 'LFHosts')

Add-PodeWebPage -Name 'Opruimen' -Icon 'delete' -Layouts @(

    New-PodeWebCard -Name 'Sessie controleren' -Content @(
        New-PodeWebText -Value 'Stap 1: controleer welke sessie je wilt opruimen. Er wordt nog niets verwijderd.'
        New-PodeWebForm -Name 'OpruimForm' -ScriptBlock {
            $hostName = $WebEvent.Data['Host']
            $sessionId = "$($WebEvent.Data['SessieId'])".Trim()
            try {
                if ($sessionId -notmatch '^[A-Za-z0-9-]{1,20}$') {
                    throw 'Sessie-id: verplicht, enkel letters, cijfers en -, max. 20 tekens.'
                }

                $params = @{
                    HostName  = $hostName
                    SessionId = $sessionId
                }
                $credential = (Get-PodeState -Name 'LFCredentials')[$hostName]
                if ($credential) { $params.Credential = $credential }
                $session = Get-LFLabSession @params

                Set-PodeState -Name 'LFPendingRemoval' -Value @{
                    HostName  = $hostName
                    SessionId = $sessionId
                    Template  = $session.Template
                    Status    = $session.Status
                    Students  = @($session.Students)
                } | Out-Null

                $vmCount = @($session.Students | ForEach-Object { @($_.VMs) }).Count
                Show-PodeWebToast -Message "Sessie ${sessionId}: $(@($session.Students).Count) studenten, $vmCount VM's. Controleer de lijst en klik op Definitief opruimen."
            }
            catch {
                Write-PodeErrorLog -ErrorRecord $_
                Remove-PodeState -Name 'LFPendingRemoval' | Out-Null
                Show-PodeWebToast -Message "Fout: $(ConvertTo-LFErrorMessage -InputObject $_)"
            }
            Sync-PodeWebTable -Name 'Te verwijderen'
        } -Content @(
            New-PodeWebSelect -Name 'Host' -Options $hostNames
            New-PodeWebTextbox -Name 'SessieId' -Placeholder 'Sessie-id'
        )
    )

    New-PodeWebCard -Name 'Wordt verwijderd' -Content @(
        New-PodeWebText -Value 'Stap 2: enkel resources met de LabForge-markering van deze sessie worden verwijderd (VM''s, schijven, netwerken, manifest en toegangsfiches). Dit kan niet ongedaan gemaakt worden.'
        New-PodeWebTable -Name 'Te verwijderen' -ScriptBlock {
            $pending = Get-PodeState -Name 'LFPendingRemoval'
            if ($pending) {
                foreach ($st in $pending.Students) {
                    [ordered]@{
                        Sessie   = $pending.SessionId
                        Host     = $pending.HostName
                        Student  = $st.StudentId
                        Status   = "$($st.Status)"
                        Machines = $st.Machines
                    }
                }
            }
        }
        New-PodeWebButton -Name 'Definitief opruimen' -ScriptBlock {
            $pending = Get-PodeState -Name 'LFPendingRemoval'
            if (-not $pending) {
                Show-PodeWebToast -Message 'Controleer eerst een sessie (stap 1).'
                return
            }

            $removals = Get-PodeState -Name 'LFRemovals'
            if ($removals.ContainsKey($pending.SessionId) -and $removals[$pending.SessionId].Status -eq 'Bezig') {
                Show-PodeWebToast -Message "Sessie $($pending.SessionId) wordt al opgeruimd."
                return
            }
            $deployment = (Get-PodeState -Name 'LFDeployments')[$pending.SessionId]
            if ($deployment -and $deployment.Status -eq 'Bezig') {
                Show-PodeWebToast -Message "Sessie $($pending.SessionId) wordt nog uitgerold. Wacht tot de uitrol klaar is."
                return
            }

            $removals[$pending.SessionId] = [hashtable]::Synchronized(@{
                    SessionId = $pending.SessionId
                    HostName  = $pending.HostName
                    Status    = 'Bezig'
                    Summary   = $null
                    Message   = $null
                    StartedAt = Get-Date
                    EndedAt   = $null
                })
            $request = @{
                HostName  = $pending.HostName
                SessionId = $pending.SessionId
            }
            Invoke-PodeTask -Name 'LFRemove' -ArgumentList @{ Request = $request } | Out-Null

            # Voor een volgende opruiming moet opnieuw gecontroleerd worden
            Remove-PodeState -Name 'LFPendingRemoval' | Out-Null
            Sync-PodeWebTable -Name 'Te verwijderen'
            Sync-PodeWebTable -Name 'Opruimacties'
            Show-PodeWebToast -Message "Opruimen van sessie $($request.SessionId) gestart."
        }
    )

    New-PodeWebCard -Name 'Opruimacties' -Content @(
        New-PodeWebTimer -Name 'VerversenOpruimen' -Interval 10 -ScriptBlock {
            Sync-PodeWebTable -Name 'Opruimacties'
        }
        New-PodeWebTable -Name 'Opruimacties' -ScriptBlock {
            $statusText = @{
                Bezig            = 'Bezig...'
                Removed          = 'Opgeruimd'
                PartiallyRemoved = 'Deels opgeruimd (opnieuw proberen)'
                Fout             = 'Fout'
            }
            $removals = Get-PodeState -Name 'LFRemovals'
            foreach ($r in @($removals.Values) | Sort-Object { $_.StartedAt } -Descending) {
                $status = "$($r.Status)"
                [ordered]@{
                    Sessie    = $r.SessionId
                    Host      = $r.HostName
                    Status    = if ($statusText.ContainsKey($status)) { $statusText[$status] } else { $status }
                    Resultaat = $r.Summary
                    Gestart   = $r.StartedAt.ToString('HH:mm:ss')
                    Klaar     = if ($r.EndedAt) { $r.EndedAt.ToString('HH:mm:ss') } else { '' }
                    Melding   = $r.Message
                }
            }
        }
    )
)