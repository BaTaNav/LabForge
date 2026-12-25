# Pagina Status (Pode.Web 0.8.3): bestaande sessies opvragen via Get-LFLabSession.
# Regel: enkel publieke LabForge-functies.

$hostNames = @(Get-PodeState -Name 'LFHosts')

Add-PodeWebPage -Name 'Status' -Icon 'clipboard-list' -Layouts @(

    New-PodeWebCard -Name 'Sessie opvragen' -Content @(
        New-PodeWebText -Value 'Laat het sessie-id leeg voor een overzicht van alle sessies op de host.'
        New-PodeWebForm -Name 'StatusForm' -ScriptBlock {
            $data = $WebEvent.Data
            $hostName = $data['Host']
            $sessionId = "$($data['SessieId'])".Trim()
            try {
                if ($sessionId -and $sessionId -notmatch '^[A-Za-z0-9-]{1,20}$') {
                    throw 'Sessie-id: enkel letters, cijfers en -, max. 20 tekens.'
                }

                $params = @{ HostName = $hostName }
                $credential = (Get-PodeState -Name 'LFCredentials')[$hostName]
                if ($credential) { $params.Credential = $credential }
                if ($sessionId) { $params.SessionId = $sessionId }

                $result = Get-LFLabSession @params

                Set-PodeState -Name 'LFStatus' -Value @{
                    Sessions = if ($sessionId) { @() } else { @($result) }
                    Detail   = if ($sessionId) { $result } else { $null }
                } | Out-Null

                $message = if ($sessionId) { "Sessie ${sessionId}: $($result.Status)" } else { "$(@($result).Count) sessie(s) op $hostName" }
                Show-PodeWebToast -Message $message
            }
            catch {
                Write-PodeErrorLog -ErrorRecord $_
                Remove-PodeState -Name 'LFStatus' | Out-Null
                Show-PodeWebToast -Message "Fout: $(ConvertTo-LFErrorMessage -InputObject $_)"
            }
            Sync-PodeWebTable -Name 'Sessies'
            Sync-PodeWebTable -Name 'Studentstatus'
        } -Content @(
            New-PodeWebSelect -Name 'Host' -Options $hostNames
            New-PodeWebTextbox -Name 'SessieId' -Placeholder 'Sessie-id (leeg = alle sessies)'
        )
    )

    New-PodeWebCard -Name 'Sessies' -Content @(
        New-PodeWebTable -Name 'Sessies' -ScriptBlock {
            $status = Get-PodeState -Name 'LFStatus'
            if ($status) {
                foreach ($s in $status.Sessions) {
                    [ordered]@{
                        Sessie     = $s.SessionId
                        Template   = $s.Template
                        Status     = $s.Status
                        Studenten  = $s.Students
                        VMs        = $s.VMs
                        Draaiend   = $s.Running
                        Aangemaakt = "$($s.CreatedAt)"
                    }
                }
            }
        }
    )

    New-PodeWebCard -Name 'Status per student' -Content @(
        New-PodeWebTable -Name 'Studentstatus' -ScriptBlock {
            $statusText = @{ Running = 'Draait'; Stopped = 'Gestopt'; Partial = 'Deels'; RolledBack = 'Teruggedraaid'; Error = 'Fout' }
            $status = Get-PodeState -Name 'LFStatus'
            if ($status -and $status.Detail) {
                foreach ($st in $status.Detail.Students) {
                    $s = "$($st.Status)"
                    [ordered]@{
                        Sessie   = $status.Detail.SessionId
                        Student  = $st.StudentId
                        Status   = if ($statusText.ContainsKey($s)) { $statusText[$s] } else { $s }
                        Manifest = $st.ManifestStatus
                        Machines = $st.Machines
                        Melding  = if ($st.Reason) { ConvertTo-LFErrorMessage -InputObject $st.Reason -MaxLength 150 } else { '' }
                    }
                }
            }
        }
    )
)