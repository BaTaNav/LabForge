function Remove-LFHyperVLab {
    <#
    .SYNOPSIS
        Provider-operatie Remove: verwijdert alle Hyper-V-resources van een sessie.
    .DESCRIPTION
        Enkel resources met exact de Notes-markering 'LabForge;session=<id>;student=<id>'.
        Volgorde:
        1. VM's stoppen en verwijderen; daarna de schijven (studentmappen in de sessiemap).
           Kan een VM niet weg, dan blijven de schijven van die student staan.
        2. Netwerk per student (switch, DHCP-scope, NAT-mappings) via Remove-LFHyperVStudentNetwork.
        3. Achtergebleven DHCP-scopes en NAT-mappings (bv. switch al weg na een crash),
           herkend aan de markering in de scope-beschrijving.
        Geeft per resource Type, Name, StudentId, Removed en Error terug.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER Credential
        Credential voor de host.
    .PARAMETER NatName
        Naam van de gedeelde NAT.
    .EXAMPLE
        Remove-LFHyperVLab -HostConfig $h -SessionId DEMO3 -Credential $cred -Confirm:$false
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [pscredential]$Credential,
        [ValidateNotNullOrEmpty()][string]$NatName = 'LabForge'
    )

    if (-not $PSCmdlet.ShouldProcess($HostConfig.ComputerName, "LabForge-resources van sessie $SessionId verwijderen")) { return }

    $plan = @{ SessionId = $SessionId; SessionRoot = $HostConfig.SessionRoot; NatName = $NatName }

    # 1. VM's en schijven
    $vmResults = @(Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
            param($Plan)
            # Exacte markering: andere sessies (bv. DEMO30 bij DEMO3) en extra tekst vallen erbuiten
            $pattern = '^LabForge;session=' + [regex]::Escape($Plan.SessionId) + ';student=([A-Za-z0-9-]+)$'
            $failedStudents = [System.Collections.Generic.HashSet[string]]::new()

            foreach ($vm in @(Get-VM)) {
                $m = [regex]::Match("$($vm.Notes)", $pattern)
                if (-not $m.Success) { continue }

                $r = [pscustomobject]@{ Type = 'VM'; Name = $vm.Name; StudentId = $m.Groups[1].Value; Removed = $false; Error = $null }
                try {
                    if ("$($vm.State)" -ne 'Off') { Stop-VM -VM $vm -TurnOff -Force -ErrorAction Stop }
                    Remove-VM -VM $vm -Force -ErrorAction Stop
                    $r.Removed = $true
                }
                catch {
                    $r.Error = $_.Exception.Message
                    [void]$failedStudents.Add($r.StudentId)
                }
                $r
            }

            # Schijven: studentmappen in de sessiemap (niet _manifest; niet als een VM van die student bleef staan)
            $sessionDir = Join-Path $Plan.SessionRoot $Plan.SessionId
            if (Test-Path -LiteralPath $sessionDir) {
                foreach ($dir in @(Get-ChildItem -LiteralPath $sessionDir -Directory | Where-Object Name -ne '_manifest')) {
                    $r = [pscustomobject]@{ Type = 'Disks'; Name = $dir.FullName; StudentId = $dir.Name; Removed = $false; Error = $null }
                    if ($failedStudents.Contains($dir.Name)) {
                        $r.Error = 'VM niet verwijderd; schijven blijven staan.'
                    }
                    else {
                        try {
                            Remove-Item -LiteralPath $dir.FullName -Recurse -Force -ErrorAction Stop
                            $r.Removed = $true
                        }
                        catch { $r.Error = $_.Exception.Message }
                    }
                    $r
                }
            }
        })

    # 2. Netwerk per student (Remove-LFHyperVStudentNetwork controleert de Notes opnieuw)
    $switches = @(Get-LFHyperVLab -HostConfig $HostConfig -SessionId $SessionId -Credential $Credential |
        Where-Object { $_.Type -eq 'VMSwitch' -and $_.SessionId -eq $SessionId })
    $netResults = foreach ($sw in $switches) {
        try {
            $n = Remove-LFHyperVStudentNetwork -HostConfig $HostConfig -SessionId $SessionId -StudentId $sw.StudentId `
                -Credential $Credential -NatName $NatName -Confirm:$false
            [pscustomobject]@{ Type = 'Network'; Name = $sw.Name; StudentId = $sw.StudentId; Removed = [bool]$n.Removed; Error = $n.Reason }
        }
        catch {
            [pscustomobject]@{ Type = 'Network'; Name = $sw.Name; StudentId = $sw.StudentId; Removed = $false; Error = $_.Exception.Message }
        }
    }

    # 3. Achtergebleven DHCP-scopes en NAT-mappings (markering staat in de scope-beschrijving)
    $orphanResults = @(Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
            param($Plan)
            $pattern = '^LabForge;session=' + [regex]::Escape($Plan.SessionId) + ';student=([A-Za-z0-9-]+)$'

            foreach ($scope in @(Get-DhcpServerv4Scope -ErrorAction SilentlyContinue)) {
                $m = [regex]::Match("$($scope.Description)", $pattern)
                if (-not $m.Success) { continue }

                $subnet = "$($scope.ScopeId)" -replace '\.0$', ''
                $r = [pscustomobject]@{ Type = 'DhcpScope'; Name = "$($scope.Name)"; StudentId = $m.Groups[1].Value; Removed = $false; Error = $null }
                try {
                    Get-NetNatStaticMapping -NatName $Plan.NatName -ErrorAction SilentlyContinue |
                        Where-Object { $_.InternalIPAddress -like "$subnet.*" } |
                        Remove-NetNatStaticMapping -Confirm:$false -ErrorAction Stop
                    Remove-DhcpServerv4Scope -ScopeId $scope.ScopeId -Force -ErrorAction Stop
                    $r.Removed = $true
                }
                catch { $r.Error = $_.Exception.Message }
                $r
            }
        })

    @(@($vmResults) + @($netResults) + @($orphanResults)) | Select-Object Type, Name, StudentId, Removed, Error
}