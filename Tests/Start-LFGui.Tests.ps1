BeforeAll {
    Import-Module "$PSScriptRoot/../LabForge.psd1" -Force

    # Stub, zodat de tests ook draaien zonder Pode
    function global:Start-PodeServer { param([scriptblock]$ScriptBlock) }
}

AfterAll {
    Remove-Item -Path Function:\Start-PodeServer -ErrorAction SilentlyContinue
}

Describe 'Start-LFGui' {
    BeforeEach {
        Mock Get-Module -ModuleName LabForge -ParameterFilter { $ListAvailable } {
            [pscustomobject]@{ Name = $Name; Version = [version]'9.9.9' }
        }
        Mock Import-Module -ModuleName LabForge -ParameterFilter { $Name -contains 'Pode' } { }
        Mock Start-PodeServer -ModuleName LabForge { }
        Mock Write-LFLog -ModuleName LabForge { }
        Mock Get-LFConfig -ModuleName LabForge {
            [pscustomobject]@{
                Hosts       = @(
                    [pscustomobject]@{ Name = 'LF-HV01'; ComputerName = 'LF-HV01' }
                    [pscustomobject]@{ Name = 'Lokaal'; ComputerName = 'localhost' }
                )
                SecretVault = 'LabForge'
            }
        }
        Mock Get-LFHostCredential -ModuleName LabForge { [pscredential]::new('u', [securestring]::new()) }
    }

    It 'start de server standaard op localhost:8085' {
        Start-LFGui
        Should -Invoke Start-PodeServer -ModuleName LabForge -Times 1 -Exactly
        InModuleScope LabForge {
            $script:LFGuiAddress | Should -Be 'localhost'
            $script:LFGuiPort | Should -Be 8085
        }
    }

    It 'haalt de credentials één keer op, enkel voor hosts op afstand' {
        Start-LFGui
        Should -Invoke Get-LFHostCredential -ModuleName LabForge -Times 1 -Exactly -ParameterFilter { $HostName -eq 'LF-HV01' }
        InModuleScope LabForge {
            $script:LFGuiHosts | Should -Be @('LF-HV01', 'Lokaal')
            $script:LFGuiCredentials.ContainsKey('LF-HV01') | Should -BeTrue
            $script:LFGuiCredentials.ContainsKey('Lokaal') | Should -BeFalse
        }
    }

    It 'start toch, met een waarschuwing, als een credential ontbreekt' {
        Mock Get-LFHostCredential -ModuleName LabForge { throw 'Geen credential' }
        Start-LFGui -WarningVariable w -WarningAction SilentlyContinue
        $w | Should -Not -BeNullOrEmpty
        Should -Invoke Start-PodeServer -ModuleName LabForge -Times 1 -Exactly
    }

    It 'geeft een duidelijke fout als Pode ontbreekt' {
        Mock Get-Module -ModuleName LabForge -ParameterFilter { $ListAvailable } { }
        { Start-LFGui } | Should -Throw '*Install-Module*'
        Should -Invoke Start-PodeServer -ModuleName LabForge -Times 0 -Exactly
    }

    It 'geeft een fout bij een te oude Pode.Web' {
        Mock Get-Module -ModuleName LabForge -ParameterFilter { $ListAvailable -and $Name -eq 'Pode.Web' } {
            [pscustomobject]@{ Name = 'Pode.Web'; Version = [version]'0.7.0' }
        }
        { Start-LFGui } | Should -Throw '*Pode.Web 0.8.3*'
    }

    It 'waarschuwt als de GUI niet enkel lokaal luistert' {
        Start-LFGui -Address '0.0.0.0' -WarningVariable w -WarningAction SilentlyContinue
        $w | Should -Not -BeNullOrEmpty
    }

    It 'weigert een poort onder 1024' {
        { Start-LFGui -Port 80 } | Should -Throw
    }
}

Describe "GUI-pagina's" {
    It 'gebruiken enkel publieke LabForge-functies' {
        $exported = @((Get-Module LabForge).ExportedFunctions.Keys)
        $files = @(Get-ChildItem -Path "$PSScriptRoot/../GUI/Pages" -Filter '*.ps1')
        $files.Count | Should -BeGreaterThan 0

        foreach ($file in $files) {
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
            $commands = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.CommandAst] }, $true) |
                ForEach-Object { $_.GetCommandName() } |
                Where-Object { $_ -match '^[A-Za-z]+-LF' }
            foreach ($command in $commands) {
                $command | Should -BeIn $exported -Because "$($file.Name) mag enkel publieke functies gebruiken"
            }
        }
    }
}