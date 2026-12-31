BeforeAll {
    . "$PSScriptRoot/../Private/Invoke-LFHostCommand.ps1"
    . "$PSScriptRoot/../Providers/HyperV/New-LFHyperVStudentNetwork.ps1"
    . "$PSScriptRoot/../Providers/HyperV/Remove-LFHyperVStudentNetwork.ps1"
    . "$PSScriptRoot/../Private/Set-LFStudentManifest.ps1"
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
    $student  = [pscustomobject]@{ StudentId = 'student01'; Name = 'Test Student' }
    $password = [securestring]::new()
}

Describe 'New-LFHyperVStudentLab' {
    BeforeEach {
        Mock New-LFHyperVStudentNetwork {
            [pscustomobject]@{
                SwitchName   = 'LF-S1-student01-net'
                Machines     = @(
                    [pscustomobject]@{ Name = 'kali';   IPAddress = '172.30.1.10'; MacAddress = '00155D4C010A' }
                    [pscustomobject]@{ Name = 'target'; IPAddress = '172.30.1.11'; MacAddress = '00155D4C010B' }
                )
                PortMappings = @()
            }
        }
        Mock Invoke-LFHostCommand {
            foreach ($m in $ArgumentList[0].Machines) {
                [pscustomobject]@{ Name = $m.Name; VMName = $m.VMName; VMId = 'x'; IPAddress = $m.IPAddress; State = 'Running'; IPReady = $true }
            }
        }
        Mock Initialize-LFHyperVGuest {
            foreach ($m in $Machines) {
                [pscustomobject]@{ Name = $m.Name; IPAddress = $m.IPAddress; Success = $true; Error = $null }
            }
        }
        Mock Remove-LFHyperVStudentNetwork { }
        Mock Set-LFStudentManifest { }
    }

    It 'maakt eerst het netwerk aan met de juiste student en poorten' {
        $null = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        Should -Invoke New-LFHyperVStudentNetwork -Times 1 -Exactly -ParameterFilter {
            $StudentId -eq 'student01' -and $SessionId -eq 'S1' -and $Ports.Count -eq 2
        }
    }

    It 'gebruikt naamconventie, CPU/RAM/image uit de template en IP/MAC uit het netwerk' {
        $null = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $m = $ArgumentList[0].Machines
            $m[0].VMName -eq 'LF-S1-student01-kali' -and $m[0].Cpu -eq 2 -and $m[0].MemoryMB -eq 4096 -and
            $m[0].Image -eq 'kali-base.vhdx' -and $m[0].MacAddress -eq '00155D4C010A' -and
            $m[1].VMName -eq 'LF-S1-student01-target' -and $m[1].IPAddress -eq '172.30.1.11'
        }
    }

    It 'geeft de Notes-markering en de switch door' {
        $null = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $ArgumentList[0].Notes -eq 'LabForge;session=S1;student=student01' -and
            $ArgumentList[0].SwitchName -eq 'LF-S1-student01-net'
        }
    }

    It 'geeft Status OK als alle VMs klaar zijn' {
        $r = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        $r.Status | Should -Be 'OK'
        $r.Machines.Count | Should -Be 2
        $r.Machines.GuestReady | Should -Not -Contain $false
    }

    It 'initialiseert enkel VMs met een IP' {
        Mock Invoke-LFHostCommand {
            [pscustomobject]@{ Name = 'kali';   VMName = 'LF-S1-student01-kali';   VMId = 'x'; IPAddress = '172.30.1.10'; State = 'Running'; IPReady = $true }
            [pscustomobject]@{ Name = 'target'; VMName = 'LF-S1-student01-target'; VMId = 'y'; IPAddress = '172.30.1.11'; State = 'Running'; IPReady = $false }
        }
        $r = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        Should -Invoke Initialize-LFHyperVGuest -Times 1 -Exactly -ParameterFilter { $Machines.Count -eq 1 -and $Machines[0].Name -eq 'kali' }
        $r.Status | Should -Be 'Warning'
    }

        It 'geeft de loginUser uit de template door, standaard root' {
        $loginTemplate = [pscustomobject]@{
            name     = 'ethical-hacking'
            machines = @(
                [pscustomobject]@{ name = 'kali';   cpu = 2; memoryMB = 2048; image = 'kali-base.vhdx'; loginUser = 'kali' }
                [pscustomobject]@{ name = 'target'; cpu = 1; memoryMB = 1024; image = 'target-base.vhdx' }
            )
        }
        Mock Invoke-LFHostCommand {
            [pscustomobject]@{ Name = 'kali';   VMName = 'LF-S1-student01-kali';   VMId = 'x'; IPAddress = '172.30.1.10'; State = 'Running'; IPReady = $true }
            [pscustomobject]@{ Name = 'target'; VMName = 'LF-S1-student01-target'; VMId = 'y'; IPAddress = '172.30.1.11'; State = 'Running'; IPReady = $true }
        }
        $null = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $loginTemplate -Ports 40000, 40001 -Password $password
        Should -Invoke Initialize-LFHyperVGuest -Times 1 -Exactly -ParameterFilter {
            $Machines.Count -eq 2 -and
            ($Machines | Where-Object Name -eq 'kali').LoginUser -eq 'kali' -and
            ($Machines | Where-Object Name -eq 'target').LoginUser -eq 'root'
        }
    }

    It 'geeft Status Warning als het wachtwoord niet gezet kon worden' {
        Mock Initialize-LFHyperVGuest {
            foreach ($m in $Machines) {
                [pscustomobject]@{ Name = $m.Name; IPAddress = $m.IPAddress; Success = $false; Error = 'SSH niet bereikbaar' }
            }
        }
        $r = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        $r.Status | Should -Be 'Warning'
        $r.Machines[0].GuestError | Should -Be 'SSH niet bereikbaar'
    }

    It 'weigert een studentobject zonder StudentId' {
        $bad = [pscustomobject]@{ Name = 'Geen id' }
        { New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $bad -Template $template -Ports 40000, 40001 -Password $password } |
            Should -Throw '*StudentId*'
        Should -Invoke New-LFHyperVStudentNetwork -Times 0 -Exactly
    }

    It 'doet niets met -WhatIf' {
        New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password -WhatIf
        Should -Invoke New-LFHyperVStudentNetwork -Times 0 -Exactly
        Should -Invoke Invoke-LFHostCommand -Times 0 -Exactly
    }

        It 'ruimt het netwerk op als de VM-aanmaak faalt' {
        Mock Invoke-LFHostCommand { throw "Basis-image 'C:\LabForge\Base\kali-base.vhdx' niet gevonden." }
        { New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password } |
            Should -Throw '*mislukt (opgeruimd)*niet gevonden*'
        Should -Invoke Remove-LFHyperVStudentNetwork -Times 1 -Exactly -ParameterFilter {
            $SessionId -eq 'S1' -and $StudentId -eq 'student01'
        }
    }

    It 'ruimt geen netwerk op dat het niet zelf aanmaakte' {
        Mock New-LFHyperVStudentNetwork { throw "Switch 'LF-S1-student01-net' bestaat al." }
        { New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password } |
            Should -Throw '*bestaat al*'
        Should -Invoke Remove-LFHyperVStudentNetwork -Times 0 -Exactly
        Should -Invoke Invoke-LFHostCommand -Times 0 -Exactly
    }
}