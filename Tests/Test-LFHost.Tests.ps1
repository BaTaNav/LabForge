BeforeAll {
    Import-Module "$PSScriptRoot/../LabForge.psd1" -Force

    $template = [pscustomobject]@{ name = 'test'; provider = 'HyperV'; machines = @() }
}

Describe 'Test-LFHost' {
    BeforeEach {
        Mock Get-LFConfig -ModuleName LabForge {
            [pscustomobject]@{
                Hosts       = @(
                    [pscustomobject]@{ Name = 'LF-HV01'; ComputerName = 'LF-HV01'; Provider = 'HyperV'; ImageRoot = 'C:\B'; SessionRoot = 'C:\S' }
                    [pscustomobject]@{ Name = 'Local'; ComputerName = 'localhost'; Provider = 'HyperV'; ImageRoot = 'C:\B'; SessionRoot = 'C:\S' }
                )
                SecretVault = 'LabForge'
            }
        }
        Mock Get-LFProvider -ModuleName LabForge {
            [pscustomobject]@{ name = 'HyperV'; commands = [pscustomobject]@{ Test = 'Test-LFHyperVHost' } }
        }
        Mock Invoke-LFProvider -ModuleName LabForge {
            [pscustomobject]@{ HostName = $Parameters.HostConfig.Name; Passed = $true; Checks = @(); UsedPorts = @() }
        }
        Mock Get-LFHostCredential -ModuleName LabForge {
            [pscredential]::new('LF-HV01\Administrator', [securestring]::new())
        }
        Mock Write-LFLog -ModuleName LabForge { }
    }

    It 'haalt de credential uit de vault voor een remote host' {
        $null = Test-LFHost -HostName 'LF-HV01' -Template $template -StudentCount 1
        Should -Invoke Get-LFHostCredential -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            $HostName -eq 'LF-HV01' -and $VaultName -eq 'LabForge'
        }
        Should -Invoke Invoke-LFProvider -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            $Operation -eq 'Test' -and $Parameters.Credential
        }
    }

    It 'gebruikt geen credential voor localhost' {
        $null = Test-LFHost -HostName 'Local' -Template $template -StudentCount 1
        Should -Invoke Get-LFHostCredential -ModuleName LabForge -Times 0 -Exactly
    }

    It 'gebruikt een meegegeven -Credential in plaats van de vault' {
        $cred = [pscredential]::new('andere', [securestring]::new())
        $null = Test-LFHost -HostName 'LF-HV01' -Template $template -StudentCount 1 -Credential $cred
        Should -Invoke Get-LFHostCredential -ModuleName LabForge -Times 0 -Exactly
    }

    It 'geeft de poorten door aan de provider' {
        $null = Test-LFHost -HostName 'LF-HV01' -Template $template -StudentCount 1 -Ports 40000, 40001
        Should -Invoke Invoke-LFProvider -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            $Parameters.Ports -contains 40001
        }
    }

        It 'geeft de geheugeninstellingen uit de config door aan de provider' {
        $config = [pscustomobject]@{
            Hosts            = @([pscustomobject]@{ Name = 'Local'; ComputerName = 'localhost'; Provider = 'HyperV'; ImageRoot = 'C:\B'; SessionRoot = 'C:\S' })
            SecretVault      = 'LabForge'
            MemoryOverheadMB = 100
            MemoryReserveMB  = 2048
        }
        $null = Test-LFHost -HostName 'Local' -Template $template -StudentCount 1 -Config $config
        Should -Invoke Invoke-LFProvider -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            $Parameters.MemoryOverheadMB -eq 100 -and $Parameters.MemoryReserveMB -eq 2048
        }
    }

    It 'laat de standaard van de provider staan als de config niets zegt' {
        $null = Test-LFHost -HostName 'Local' -Template $template -StudentCount 1
        Should -Invoke Invoke-LFProvider -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            -not $Parameters.ContainsKey('MemoryOverheadMB') -and -not $Parameters.ContainsKey('MemoryReserveMB')
        }
    }

    It 'gooit een fout bij een onbekende host' {
        { Test-LFHost -HostName 'Bestaat-niet' -Template $template -StudentCount 1 } |
            Should -Throw '*niet gevonden*'
    }

    It 'geeft een resultaat (geen exception) als de credential ontbreekt' {
        Mock Get-LFHostCredential -ModuleName LabForge { throw 'Geen credential voor host' }
        $r = Test-LFHost -HostName 'LF-HV01' -Template $template -StudentCount 1
        $r.Passed | Should -BeFalse
        $r.Checks[0].Name | Should -Be 'Credential'
        Should -Invoke Invoke-LFProvider -ModuleName LabForge -Times 0 -Exactly
    }
}