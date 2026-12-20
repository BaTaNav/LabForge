BeforeAll {
    Import-Module "$PSScriptRoot/../LabForge.psd1" -Force
}

Describe 'Start-LFLabSession' {
    BeforeEach {
        Mock Get-LFConfig -ModuleName LabForge {
            [pscustomobject]@{
                Hosts          = @([pscustomobject]@{ Name = 'LF-HV01'; ComputerName = 'LF-HV01'; Provider = 'HyperV'; ImageRoot = 'C:\B'; SessionRoot = 'C:\S' })
                Ports          = [pscustomobject]@{ Start = 40000; End = 40999 }
                ThrottleLimit  = 5
                PasswordLength = 14
                SecretVault    = 'LabForge'
            }
        }
        Mock Get-LFTemplate -ModuleName LabForge {
            [pscustomobject]@{
                name     = 'alpine-test'
                provider = 'HyperV'
                machines = @([pscustomobject]@{ name = 'alpine'; ports = @([pscustomobject]@{ internalPort = 22 }) })
            }
        }
        Mock Import-LFClassList -ModuleName LabForge {
            1..$Count | ForEach-Object { [pscustomobject]@{ StudentId = 'student{0:D2}' -f $_; DisplayName = "Student $_" } }
        }
        Mock Resolve-LFProviderName -ModuleName LabForge { 'HyperV' }
        Mock Get-LFProvider -ModuleName LabForge { [pscustomobject]@{ name = 'HyperV' } }
        Mock Get-LFHostCredential -ModuleName LabForge { [pscredential]::new('LF-HV01\Administrator', [securestring]::new()) }
        Mock Get-LFSessionManifest -ModuleName LabForge { $null }
        Mock Test-LFHost -ModuleName LabForge { [pscustomobject]@{ Passed = $true; Checks = @(); UsedPorts = @(5985) } }
        Mock Invoke-LFParallelDeployment -ModuleName LabForge {
            foreach ($s in $Students) { [pscustomobject]@{ StudentId = $s.StudentId; Status = 'OK'; Reason = $null } }
        }
        Mock Write-LFLog -ModuleName LabForge { }
        Mock Export-LFAccessList -ModuleName LabForge { [pscustomobject]@{ CsvPath = 'x.csv'; HtmlPath = 'x.html' } }
    }

    It 'rolt uit en geeft Deployed met de naam uit de klaslijst' {
        $r = Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 3 -SessionId T1
        $r.Status | Should -Be 'Deployed'
        $r.Students.Count | Should -Be 3
        $r.Students[0].DisplayName | Should -Be 'Student 1'
        Should -Invoke Import-LFClassList -ModuleName LabForge -Times 1 -Exactly -ParameterFilter { $Count -eq 3 }
    }

    It 'weigert een sessie-id die al bestaat' {
        Mock Get-LFSessionManifest -ModuleName LabForge { [pscustomobject]@{ Session = [pscustomobject]@{ Status = 'Deployed' } } }
        { Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 2 -SessionId T1 } |
            Should -Throw '*bestaat al*'
        Should -Invoke Test-LFHost -ModuleName LabForge -Times 0 -Exactly
        Should -Invoke Invoke-LFParallelDeployment -ModuleName LabForge -Times 0 -Exactly
    }

    It 'stopt als de pre-checks falen' {
        Mock Test-LFHost -ModuleName LabForge {
            [pscustomobject]@{ Passed = $false; UsedPorts = @(); Checks = @([pscustomobject]@{ Name = 'Geheugen'; Status = 'Error'; Message = 'Te weinig geheugen' }) }
        }
        { Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 2 -SessionId T1 } |
            Should -Throw '*Geheugen: Te weinig geheugen*'
        Should -Invoke Invoke-LFParallelDeployment -ModuleName LabForge -Times 0 -Exactly
    }

    It 'slaat poorten over die op de host al in gebruik zijn' {
        Mock Test-LFHost -ModuleName LabForge { [pscustomobject]@{ Passed = $true; Checks = @(); UsedPorts = @(40000, 40001) } }
        $null = Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 2 -SessionId T1
        Should -Invoke Invoke-LFParallelDeployment -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            $PortAssignments[0].Ports[0] -eq 40002 -and $PortAssignments[1].Ports[0] -eq 40003
        }
    }

    It 'geeft config-waarden door aan de uitrol' {
        $null = Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 2 -SessionId T1
        Should -Invoke Invoke-LFParallelDeployment -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            $ThrottleLimit -eq 5 -and $PasswordLength -eq 14 -and $SessionId -eq 'T1'
        }
    }

    It 'geeft PartiallyDeployed als een student faalt' {
        Mock Invoke-LFParallelDeployment -ModuleName LabForge {
            [pscustomobject]@{ StudentId = 'student01'; Status = 'OK'; Reason = $null }
            [pscustomobject]@{ StudentId = 'student02'; Status = 'Error'; Reason = 'fout' }
        }
        $r = Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 2 -SessionId T1
        $r.Status | Should -Be 'PartiallyDeployed'
    }

    It 'voert met -WhatIf de pre-checks uit maar rolt niets uit' {
        $null = Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 2 -SessionId T1 -WhatIf
        Should -Invoke Test-LFHost -ModuleName LabForge -Times 1 -Exactly
        Should -Invoke Invoke-LFParallelDeployment -ModuleName LabForge -Times 0 -Exactly
    }

    It 'gooit een fout bij een onbekende host' {
        { Start-LFLabSession -HostName BESTAATNIET -TemplateName alpine-test -StudentCount 2 } | Should -Throw '*niet gevonden*'
    }

    It 'weigert 0 studenten (ValidateRange)' {
        { Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 0 } | Should -Throw
    }

    It 'weigert een ongeldige sessie-id (ValidatePattern)' {
        { Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 1 -SessionId 'S1;x' } | Should -Throw
    }
}