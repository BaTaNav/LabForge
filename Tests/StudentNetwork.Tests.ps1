BeforeAll {
    . "$PSScriptRoot/../Private/Invoke-LFHostCommand.ps1"
    . "$PSScriptRoot/../Providers/HyperV/New-LFHyperVStudentNetwork.ps1"
    . "$PSScriptRoot/../Providers/HyperV/Remove-LFHyperVStudentNetwork.ps1"

    $hostConfig = [pscustomobject]@{
        Name = 'LF-HV01'; ComputerName = 'LF-HV01'; Provider = 'HyperV'
        ImageRoot = 'C:\B'; SessionRoot = 'C:\S'
    }
    $template = [pscustomobject]@{
        name     = 'ethical-hacking'
        machines = @(
            [pscustomobject]@{
                name  = 'kali'
                ports = @(
                    [pscustomobject]@{ name = 'ssh'; internalPort = 22;   protocol = 'TCP' }
                    [pscustomobject]@{ name = 'rdp'; internalPort = 3389; protocol = 'TCP' }
                )
            }
            [pscustomobject]@{ name = 'target'; ports = @() }
        )
    }
}

Describe 'New-LFHyperVStudentNetwork' {
    BeforeEach {
        Mock Invoke-LFHostCommand { [pscustomobject]@{ SwitchName = $ArgumentList[0].SwitchName } }
    }

    It 'gebruikt de naamconventie en Notes-markering' {
        $null = New-LFHyperVStudentNetwork -HostConfig $hostConfig -SessionId 'S1' -StudentId 'student01' -Template $template -Ports 40000, 40001
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $ArgumentList[0].SwitchName -eq 'LF-S1-student01-net' -and
            $ArgumentList[0].Notes -eq 'LabForge;session=S1;student=student01'
        }
    }

    It 'koppelt elke templatepoort aan de volgende externe poort' {
        $null = New-LFHyperVStudentNetwork -HostConfig $hostConfig -SessionId 'S1' -StudentId 'student01' -Template $template -Ports 40000, 40001
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $p = $ArgumentList[0].Ports
            $p.Count -eq 2 -and
            $p[0].ExternalPort -eq 40000 -and $p[0].InternalPort -eq 22 -and $p[0].Machine -eq 'kali' -and
            $p[1].ExternalPort -eq 40001 -and $p[1].InternalPort -eq 3389
        }
    }

    It 'geeft elke machine een eigen host-octet' {
        $null = New-LFHyperVStudentNetwork -HostConfig $hostConfig -SessionId 'S1' -StudentId 'student01' -Template $template -Ports 40000, 40001
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $m = $ArgumentList[0].Machines
            $m[0].Name -eq 'kali' -and $m[0].HostOctet -eq 10 -and
            $m[1].Name -eq 'target' -and $m[1].HostOctet -eq 11
        }
    }

    It 'gooit een fout als het aantal poorten niet klopt' {
        { New-LFHyperVStudentNetwork -HostConfig $hostConfig -SessionId 'S1' -StudentId 'student01' -Template $template -Ports 40000 } |
            Should -Throw '*Aantal poorten*'
        Should -Invoke Invoke-LFHostCommand -Times 0 -Exactly
    }

    It 'weigert ongeldige tekens in de sessie-id' {
        { New-LFHyperVStudentNetwork -HostConfig $hostConfig -SessionId 'S1;x' -StudentId 'student01' -Template $template -Ports 40000, 40001 } |
            Should -Throw
    }

    It 'doet niets met -WhatIf' {
        New-LFHyperVStudentNetwork -HostConfig $hostConfig -SessionId 'S1' -StudentId 'student01' -Template $template -Ports 40000, 40001 -WhatIf
        Should -Invoke Invoke-LFHostCommand -Times 0 -Exactly
    }
}

Describe 'Remove-LFHyperVStudentNetwork' {
    BeforeEach { Mock Invoke-LFHostCommand { } }

    It 'geeft naam en markering door' {
        Remove-LFHyperVStudentNetwork -HostConfig $hostConfig -SessionId 'S1' -StudentId 'student01' -Confirm:$false
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $ArgumentList[0].SwitchName -eq 'LF-S1-student01-net' -and
            $ArgumentList[0].Notes -eq 'LabForge;session=S1;student=student01'
        }
    }

    It 'doet niets met -WhatIf' {
        Remove-LFHyperVStudentNetwork -HostConfig $hostConfig -SessionId 'S1' -StudentId 'student01' -WhatIf
        Should -Invoke Invoke-LFHostCommand -Times 0 -Exactly
    }
}