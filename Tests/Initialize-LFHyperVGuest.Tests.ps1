BeforeAll {
    . "$PSScriptRoot/../Private/Invoke-LFHostCommand.ps1"
    . "$PSScriptRoot/../Providers/HyperV/Initialize-LFHyperVGuest.ps1"

    $hostConfig = [pscustomobject]@{ Name = 'LF-HV01'; ComputerName = 'LF-HV01' }
    $machines = @(
        [pscustomobject]@{ Name = 'kali'; IPAddress = '172.30.1.10'; VMId = 'x'; State = 'Running' }
        [pscustomobject]@{ Name = 'target'; IPAddress = '172.30.1.11'; VMId = 'y'; State = 'Running' }
    )
    $password = [securestring]::new()
}

Describe 'Initialize-LFHyperVGuest' {
    BeforeEach { Mock Invoke-LFHostCommand { } }

    It 'stuurt enkel naam en IP van de machines naar de host' {
        $null = Initialize-LFHyperVGuest -HostConfig $hostConfig -Machines $machines -Password $password
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $m = $ArgumentList[0].Machines
            $m.Count -eq 2 -and $m[0].IPAddress -eq '172.30.1.10' -and
            -not $m[0].PSObject.Properties['VMId']
        }
    }

        It 'stuurt de loginUser per machine mee, standaard root' {
        $withLogin = @(
            [pscustomobject]@{ Name = 'kali'; IPAddress = '172.30.1.10'; LoginUser = 'kali' }
            [pscustomobject]@{ Name = 'lab-srv'; IPAddress = '172.30.1.11' }
        )
        $null = Initialize-LFHyperVGuest -HostConfig $hostConfig -Machines $withLogin -Password $password
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $m = $ArgumentList[0].Machines
            $m[0].LoginUser -eq 'kali' -and $m[1].LoginUser -eq 'root'
        }
    }

    It 'geeft het wachtwoord door als SecureString' {
        $null = Initialize-LFHyperVGuest -HostConfig $hostConfig -Machines $machines -Password $password
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $ArgumentList[0].Password -is [securestring]
        }
    }

    It 'gebruikt standaard de beheersleutel in C:\LabForge\Keys' {
        $null = Initialize-LFHyperVGuest -HostConfig $hostConfig -Machines $machines -Password $password
        Should -Invoke Invoke-LFHostCommand -Times 1 -Exactly -ParameterFilter {
            $ArgumentList[0].KeyPath -eq 'C:\LabForge\Keys\labforge_ed25519'
        }
    }
}