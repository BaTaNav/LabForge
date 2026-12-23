function Remove-LFHyperVLab {
    <#
    .SYNOPSIS
        Provider-operatie Remove: verwijdert alle Hyper-V-resources van een sessie.
    .DESCRIPTION
        Volgorde:
        1. VM's stoppen en verwijderen:
           - VM's met exact de Notes-markering 'LabForge;session=<id>;student=<id>';
           - VM's ZONDER Notes (crash tussen New-VM en Set-VM -Notes), enkel als hun naam
             in het manifest van deze sessie staat én al hun schijven in de sessiemap liggen.
           Daarna de schijven (studentmappen); kan een VM niet weg, dan blijven zijn schijven staan.
        2. Netwerk per student (switch, DHCP-scope, NAT-mappings) via Remove-LFHyperVStudentNetwork.
        3. Achtergebleven DHCP-scopes en NAT-mappings (markering in de scope-beschrijving).
        Geeft per resource Type, Name, StudentId, Via, Removed en Error terug.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER Credential
        Credential voor de host.
    .PARAMETER Manifest
        Sessiemanifest (uit Get-LFSessionManifest), of $null als er geen is.
    .PARAMETER NatName
        Naam van de gedeelde NAT.
    .EXAMPLE
        Remove-LFHyperVLab -HostConfig $h -SessionId DEMO3 -Manifest $m -Credential $cred -Confirm:$false
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [pscredential]$Credential,
        [AllowNull()][pscustomobject]$Manifest,
        [ValidateNotNullOrEmpty()][string]$NatName = 'LabForge'
    )

    if (-not $PSCmdlet.ShouldProcess($HostConfig.ComputerName, "LabForge-resources van sessie $SessionId verwijderen")) { return }

    # VM's die volgens het manifest (nog) bestaan of gepland waren
    $expectedVms = @()
    if ($Manifest) {
        $expectedVms = @(foreach ($s in @($Manifest.Students)) {
                foreach ($r in @($s.Resources)) {
                    if ($r.Type -eq 'VM' -and $r.Status -ne 'Removed') {
                        [pscustomobject]@{ Name = $r.Name; StudentId = $s.StudentId }
                    }
                }
            })
    }

    $plan = @{
        SessionId   = $SessionId
        SessionRoot = $HostConfig.SessionRoot
        NatName     = $NatName
        ExpectedVMs = $expectedVms
    }

    # 1. VM's en schijven
    $vmResults = @(Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
            param($Plan)
            # Exacte markering: andere sessies (bv. DEMO30 bij DEMO3) en extra tekst vallen erbuiten
            $pattern = '^LabForge;session=' + [regex]::Escape($Plan.SessionId) + ';student=([A-Za-z0-9-]+)$'
            $sessionDir = Join-Path $Plan.SessionRoot $Plan.SessionId
            $sessionFull = [System.IO.Path]::GetFullPath($sessionDir).TrimEnd('\') + '\'
            $failedStudents = [System.Collections.Generic.HashSet[string]]::new()

            $removeVm = {
                param($VM, $StudentId, $Via)
                $r = [pscustomobject]@{ Type = 'VM'; Name = $VM.Name; StudentId = $StudentId; Via = $Via; Removed = $false; Error = $null }
                try {
                    if ("$($VM.State)" -ne 'Off') { Stop-VM -VM $VM -TurnOff -Force -ErrorAction Stop }
                    Remove-VM -VM $VM -Force -ErrorAction Stop
                    $r.Removed = $true
                }
                catch {
                    $r.Error = $_.Exception.Message
                    [void]$failedStudents.Add($StudentId)
                }
                $r
            }

            foreach ($vm in @(Get-VM)) {
                $m = [regex]::Match("$($vm.Notes)", $pattern)
                if ($m.Success) {
                    & $removeVm $vm $m.Groups[1].Value 'Notes'
                    continue
                }

                # Geen markering: enkel als de naam exact in het manifest staat
                # én al zijn schijven in de sessiemap liggen (crash tussen New-VM en Set-VM -Notes)
                if ("$($vm.Notes)" -ne '') { continue }
                $expected = @($Plan.ExpectedVMs) | Where-Object { $_.Name -eq $vm.Name } | Select-Object -First 1
                if (-not $expected) { continue }

                $disks = @(Get-VMHardDiskDrive -VM $vm | ForEach-Object Path)
                $outside = @($disks | Where-Object {
                        -not [System.IO.Path]::GetFullPath($_).StartsWith($sessionFull, [System.StringComparison]::OrdinalIgnoreCase)
                    })
                if ($disks.Count -gt 0 -and $outside.Count -eq 0) {
                    & $removeVm $vm $expected.StudentId 'Manifest'
                }
            }

            # Schijven: studentmappen in de sessiemap (niet _manifest; niet als een VM van die student bleef staan)
            if (Test-Path -LiteralPath $sessionDir) {
                foreach ($dir in @(Get-ChildItem -LiteralPath $sessionDir -Directory | Where-Object Name -ne '_manifest')) {
                    $r = [pscustomobject]@{ Type = 'Disks'; Name = $dir.FullName; StudentId = $dir.Name; Via = 'Sessiemap'; Removed = $false; Error = $null }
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
            [pscustomobject]@{ Type = 'Network'; Name = $sw.Name; StudentId = $sw.StudentId; Via = 'Notes'; Removed = [bool]$n.Removed; Error = $n.Reason }
        }
        catch {
            [pscustomobject]@{ Type = 'Network'; Name = $sw.Name; StudentId = $sw.StudentId; Via = 'Notes'; Removed = $false; Error = $_.Exception.Message }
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
                $r = [pscustomobject]@{ Type = 'DhcpScope'; Name = "$($scope.Name)"; StudentId = $m.Groups[1].Value; Via = 'Scope'; Removed = $false; Error = $null }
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

    @(@($vmResults) + @($netResults) + @($orphanResults)) | Select-Object Type, Name, StudentId, Via, Removed, Error
}