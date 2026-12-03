BeforeAll {
    . "$PSScriptRoot/../Private/Invoke-LFHostCommand.ps1"
    . "$PSScriptRoot/../Providers/HyperV/New-LFHyperVStudentNetwork.ps1"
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
    }

    It 'geeft Status Warning als een VM geen IP rapporteert' {
        Mock Invoke-LFHostCommand {
            [pscustomobject]@{ Name = 'kali'; VMName = 'LF-S1-student01-kali'; VMId = 'x'; IPAddress = '172.30.1.10'; State = 'Running'; IPReady = $false }
        }
        $r = New-LFHyperVStudentLab -HostConfig $hostConfig -SessionId 'S1' -Student $student -Template $template -Ports 40000, 40001 -Password $password
        $r.Status | Should -Be 'Warning'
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
}