# Herbruikbare contracttest: draait automatisch voor ELKE map in Providers/.
BeforeDiscovery {
    $script:ProviderNames = (Get-ChildItem -Path (Join-Path $PSScriptRoot '..' 'Providers') -Directory).Name
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'LabForge.psd1') -Force
}

Describe 'Provider-contract: <_>' -ForEach $ProviderNames {
    It 'heeft een geldig provider.json en alle verplichte functies/parameters' {
        InModuleScope LabForge -Parameters @{ Name = $_ } {
            param($Name)
            $provider = Get-LFProvider -Name $Name
            $provider.name | Should -Be $Name
        }
    }
}

Describe 'Get-LFProvider' {
    It 'geeft een fout met beschikbare providers bij een onbekende naam' {
        InModuleScope LabForge {
            { Get-LFProvider -Name 'BestaatNiet' } | Should -Throw '*Beschikbaar: *HyperV*'
        }
    }

    It 'weigert een provider waarvan een functie ontbreekt' {
        InModuleScope LabForge -Parameters @{ Root = $TestDrive } {
            param($Root)
            New-Item -ItemType Directory -Path (Join-Path $Root 'Kapot') | Out-Null
            @{ name = 'Kapot'; commands = @{ Test = 'Test-LFKapot'; New = 'New-LFKapot'; Get = 'Get-LFKapot'; Remove = 'Remove-LFKapot' } } |
                ConvertTo-Json | Set-Content -Path (Join-Path $Root 'Kapot' 'provider.json')

            { Get-LFProvider -Name 'Kapot' -ProviderRoot $Root } | Should -Throw '*bestaat niet*'
        }
    }
}

Describe 'Resolve-LFProviderName' {
    It 'gebruikt de provider van de host' {
        InModuleScope LabForge {
            $hostConfig = [pscustomobject]@{ Name = 'h1'; Provider = 'HyperV' }
            Resolve-LFProviderName -Template ([pscustomobject]@{ name = 't' }) -HostConfig $hostConfig | Should -Be 'HyperV'
        }
    }

    It 'geeft een fout als template en host een andere provider vragen' {
        InModuleScope LabForge {
            $hostConfig = [pscustomobject]@{ Name = 'h1'; Provider = 'HyperV' }
            { Resolve-LFProviderName -Template ([pscustomobject]@{ name = 't'; provider = 'Docker' }) -HostConfig $hostConfig } |
                Should -Throw '*Docker*'
        }
    }
}

Describe 'Invoke-LFProvider' {
    It 'roept de functie uit het manifest aan met de parameters' {
        InModuleScope LabForge {
            $provider = Get-LFProvider -Name 'HyperV'
            Mock Get-LFHyperVLab { 'ok' }
            Invoke-LFProvider -Provider $provider -Operation Get -Parameters @{ HostConfig = [pscustomobject]@{}; SessionId = 'S1' } |
                Should -Be 'ok'
            Should -Invoke Get-LFHyperVLab -Times 1 -ParameterFilter { $SessionId -eq 'S1' }
        }
    }
}