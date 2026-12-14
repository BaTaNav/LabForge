BeforeAll {
    . "$PSScriptRoot/../Private/Invoke-LFHostCommand.ps1"
    . "$PSScriptRoot/../Private/Set-LFStudentManifest.ps1"
    . "$PSScriptRoot/../Providers/HyperV/New-LFHyperVStudentNetwork.ps1"
    . "$PSScriptRoot/../Providers/HyperV/Remove-LFHyperVStudentNetwork.ps1"
    . "$PSScriptRoot/../Providers/HyperV/Initialize-LFHyperVGuest.ps1"
    . "$PSScriptRoot/../Providers/HyperV/New-LFHyperVStudentLab.ps1"

    $hostConfig = [pscustomobject]@{
        Name = 'LF-HV01'; ComputerName = 'LF-HV01'; Provider = 'HyperV'
        ImageRoot = 'C:\LabForge\Base'; SessionRoot = 'C:\LabForge\Sessions'
    }
    $template = [pscustomobject]@{
        name     = 'ethical-hacking'
        machines = @(
            [pscustomobject]@{ name = 'kali';   cpu = 2; memoryMB = 4096; image = 'kali-base.vhdx' }
            [pscustomobject]@{ name = 'target'; cpu = 1; memoryMB = 2048; image = 'target-base.vhdx' }
        )
    }
    $student  = [pscustomobject]@{ StudentId = 'student01' }
    $password = [securestring]::new()
}

Describe 'New-LFHyperVStudentLab - manifest' {
    BeforeEach {
        $script:calls = [System.Collections.Generic.List[string]]::new()
        Mock Set-LFStudentManifest { $script:calls.Add("manifest:$Status") }
        Mock New-LFHyperVStudentNetwork {
            $script:calls.Add('network')
            [pscustomobject]@{
                SwitchName   = 'LF-S1-student01-net'
                Subnet       = '172.30.1.0/24'
                Machines     = @(
                    [pscustomobject]@{ Name = 'kali';   IPAddress = '172.30.1.10'; MacAddress = '00155D4C010A' }
                    [pscustomobject]@{ Name = 'target'; IPAddress = '172.30.1.11'; MacAddress = '00155D4C010B' }
                )
                PortMappings = @(
                    [pscustomobject]@{ ExternalPort = 40000; InternalIPAddress = '172.30.1.10'; InternalPort = 22 }
                    [pscustomobject]@{ ExternalPort = 40001; InternalIPAddress = '172.30.1.10'; InternalPort = 3389 }
                )
            }
        }
        Mock Invoke-LFHostCommand {
            $script:calls.Add('vms')
            foreach ($m in $ArgumentList[0].Machines) {
                [pscustomobject]@{ Name = $m.Name; VMName = $m.VMName; VMId = "id-$($m.Name)"; IPAddress = $m.IPAddress; Disk = "C:\x\$($m.Name).vhdx"; State = 'Running'; IPReady = $true }
            }
        }
        Mock Initialize-LFHyperVGuest {
            foreach ($m in $Machines) { [pscustomobject]@{ Name = $m.Name; Success = $true; Error = $null } }
        }
        Mock Remove-LFHyperVStudentNetwork { }
    }

    It 'zet alle resources als Planned in het manifest VÓÓR het netwerk' {
        $null = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        $script:calls[0] | Should -Be 'manifest:Deploying'
        $script:calls[1] | Should -Be 'network'
        # switch + scope + 2 mappings + 2 VM's + 2 schijven = 8
        Should -Invoke Set-LFStudentManifest -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'Deploying' -and $RequireNew -and
            @($Resources | Where-Object Status -eq 'Planned').Count -eq 8
        }
    }

    It 'markeert netwerk en VMs als Created met hun Id' {
        $null = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        Should -Invoke Set-LFStudentManifest -Times 1 -Exactly -ParameterFilter {
            ($Resources | Where-Object Type -eq 'DhcpScope').Id -eq '172.30.1.0/24'
        }
        Should -Invoke Set-LFStudentManifest -Times 1 -Exactly -ParameterFilter {
            ($Resources | Where-Object { $_.Type -eq 'VM' -and $_.Name -eq 'LF-S1-student01-kali' }).Id -eq 'id-kali'
        }
    }

    It 'eindigt met status Deployed' {
        $null = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        $script:calls[-1] | Should -Be 'manifest:Deployed'
    }

    It 'zet alles op Removed en de student op RolledBack bij een fout' {
        Mock Invoke-LFHostCommand { throw 'VM-aanmaak mislukt' }
        { New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password } |
            Should -Throw '*opgeruimd*'
        Should -Invoke Set-LFStudentManifest -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'RolledBack' -and @($Resources | Where-Object Status -ne 'Removed').Count -eq 0
        }
    }

    It 'maakt niets aan als het manifest niet geschreven kan worden' {
        Mock Set-LFStudentManifest -ParameterFilter { $RequireNew } { throw "Student 'student01' heeft al een labo" }
        { New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password } |
            Should -Throw '*heeft al een labo*'
        Should -Invoke New-LFHyperVStudentNetwork -Times 0 -Exactly
    }
}