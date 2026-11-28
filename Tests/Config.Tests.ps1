BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'LabForge.psd1') -Force
    $script:ConfigPath = Join-Path $PSScriptRoot '..' 'Config' 'labforge.config.example.json'

    # Hulpfunctie: kopie van de echte config aanpassen en wegschrijven in TestDrive
    function New-TestConfig {
        param([scriptblock]$Change, [string]$Name)
        $cfg = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
        & $Change $cfg
        $path = Join-Path $TestDrive "$Name.json"
        $cfg | ConvertTo-Json -Depth 10 | Set-Content -Path $path
        $path
    }
}

Describe 'Get-LFConfig' {
        It 'leest het voorbeeldconfig zonder fouten' {
        InModuleScope LabForge -Parameters @{ P = $ConfigPath } {
            param($P)
            { Get-LFConfig -Path $P } | Should -Not -Throw
        }
    }

    It 'maakt relatieve paden absoluut' {
        InModuleScope LabForge -Parameters @{ P = $ConfigPath } {
            param($P)
            $config = Get-LFConfig -Path $P
            [System.IO.Path]::IsPathRooted($config.Paths.Templates) | Should -BeTrue
            [System.IO.Path]::IsPathRooted($config.Paths.Logs)      | Should -BeTrue
        }
    }

    It 'geeft een duidelijke fout als de config ontbreekt' {
        InModuleScope LabForge {
            { Get-LFConfig -Path 'C:\bestaat\niet.json' } | Should -Throw '*niet gevonden*'
        }
    }

    It 'weigert Ports.End <= Ports.Start' {
        $path = New-TestConfig -Name 'bad-ports' -Change { param($c) $c.Ports.End = $c.Ports.Start }
        InModuleScope LabForge -Parameters @{ P = $path } {
            param($P)
            { Get-LFConfig -Path $P } | Should -Throw '*Ports.End*'
        }
    }

    It 'weigert een config zonder verplicht veld' {
        $path = New-TestConfig -Name 'missing-field' -Change { param($c) $c.PSObject.Properties.Remove('ThrottleLimit') }
        InModuleScope LabForge -Parameters @{ P = $path } {
            param($P)
            { Get-LFConfig -Path $P } | Should -Throw '*ThrottleLimit*'
        }
    }

    It 'weigert een onbekend veld (tikfout)' {
        $path = New-TestConfig -Name 'unknown-field' -Change { param($c) $c | Add-Member -NotePropertyName 'Throttlelimit2' -NotePropertyValue 5 }
        InModuleScope LabForge -Parameters @{ P = $path } {
            param($P)
            { Get-LFConfig -Path $P } | Should -Throw '*ongeldig*'
        }
    }

    It 'weigert dubbele hostnamen' {
        $path = New-TestConfig -Name 'duplicate-host' -Change { param($c) $c.Hosts = @($c.Hosts[0], $c.Hosts[0]) }
        InModuleScope LabForge -Parameters @{ P = $path } {
            param($P)
            { Get-LFConfig -Path $P } | Should -Throw '*dubbele hostnaam*'
        }
    }

    It 'weigert een wachtwoordlengte onder 12' {
        $path = New-TestConfig -Name 'short-password' -Change { param($c) $c.PasswordLength = 8 }
        InModuleScope LabForge -Parameters @{ P = $path } {
            param($P)
            { Get-LFConfig -Path $P } | Should -Throw '*PasswordLength*'
        }
    }
}

Describe 'Get-LFTemplate gebruikt de config' {
    It 'vindt templates zonder -TemplateRoot (via Paths.Templates)' {
        InModuleScope LabForge {
            Mock Get-LFConfig { [pscustomobject]@{ Paths = [pscustomobject]@{ Templates = (Join-Path $script:LFModuleRoot 'Templates') } } }
            (Get-LFTemplate -Name 'ethical-hacking').name | Should -Be 'ethical-hacking'
            Should -Invoke Get-LFConfig -Times 1
        }
    }
}