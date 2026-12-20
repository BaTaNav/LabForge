BeforeAll {
    Import-Module "$PSScriptRoot/../LabForge.psd1" -Force
}

Describe 'Get-LFLabSession' {
    BeforeEach {
        Mock Get-LFConfig -ModuleName LabForge {
            [pscustomobject]@{
                Hosts       = @([pscustomobject]@{ Name = 'LF-HV01'; ComputerName = 'LF-HV01'; Provider = 'HyperV'; SessionRoot = 'C:\S' })
                SecretVault = 'LabForge'
            }
        }
        Mock Get-LFHostCredential -ModuleName LabForge { [pscredential]::new('u', [securestring]::new()) }
        Mock Get-LFProvider -ModuleName LabForge { [pscustomobject]@{ name = 'HyperV' } }

        Mock Get-LFSessionManifest -ModuleName LabForge {
            [pscustomobject]@{
                Session  = [pscustomobject]@{ SessionId = 'S1'; Template = 'alpine-test'; Status = 'Deployed'; Students = @('student01', 'student02', 'student03', 'student04'); CreatedAt = 'x' }
                Students = @(
                    [pscustomobject]@{ StudentId = 'student01'; Status = 'Deployed'; Resources = @([pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student01-alpine'; Status = 'Created' }) }
                    [pscustomobject]@{ StudentId = 'student02'; Status = 'Deployed'; Resources = @([pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student02-alpine'; Status = 'Created' }) }
                    [pscustomobject]@{ StudentId = 'student03'; Status = 'Deployed'; Resources = @([pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student03-alpine'; Status = 'Created' }) }
                    [pscustomobject]@{ StudentId = 'student04'; Status = 'RolledBack'; Resources = @([pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student04-alpine'; Status = 'Removed' }) }
                )
            }
        }
        Mock Invoke-LFProvider -ModuleName LabForge {
            [pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student01-alpine'; SessionId = 'S1'; StudentId = 'student01'; State = 'Running'; IPAddress = '172.30.1.10' }
            [pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student02-alpine'; SessionId = 'S1'; StudentId = 'student02'; State = 'Off'; IPAddress = $null }
            [pscustomobject]@{ Type = 'VM'; Name = 'LF-WEES-student01-alpine'; SessionId = 'WEES'; StudentId = 'student01'; State = 'Running'; IPAddress = $null }
        }
    }

    It 'toont per student Running, Stopped, Error en RolledBack' {
        $r = Get-LFLabSession -HostName LF-HV01 -SessionId S1
        ($r.Students | Where-Object StudentId -eq 'student01').Status | Should -Be 'Running'
        ($r.Students | Where-Object StudentId -eq 'student02').Status | Should -Be 'Stopped'
        ($r.Students | Where-Object StudentId -eq 'student03').Status | Should -Be 'Error'
        ($r.Students | Where-Object StudentId -eq 'student03').Reason | Should -BeLike '*LF-S1-student03-alpine*'
        ($r.Students | Where-Object StudentId -eq 'student04').Status | Should -Be 'RolledBack'
    }

    It 'toont IP en status per VM' {
        $r = Get-LFLabSession -HostName LF-HV01 -SessionId S1
        ($r.Students | Where-Object StudentId -eq 'student01').Machines | Should -Be 'LF-S1-student01-alpine: Running (172.30.1.10)'
    }

    It 'toont zonder -SessionId ook sessies zonder manifest' {
        $list = @(Get-LFLabSession -HostName LF-HV01)
        $list.Count | Should -Be 2
        ($list | Where-Object SessionId -eq 'S1').Status | Should -Be 'Deployed'
        ($list | Where-Object SessionId -eq 'WEES').Status | Should -Be 'Geen manifest'
        ($list | Where-Object SessionId -eq 'WEES').Running | Should -Be 1
    }

    It 'scant met * als er geen sessie-id is' {
        $null = Get-LFLabSession -HostName LF-HV01
        Should -Invoke Invoke-LFProvider -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            $Operation -eq 'Get' -and $Parameters.SessionId -eq '*'
        }
    }

    It 'gooit een fout voor een onbekende sessie' {
        Mock Get-LFSessionManifest -ModuleName LabForge { }
        Mock Invoke-LFProvider -ModuleName LabForge { }
        { Get-LFLabSession -HostName LF-HV01 -SessionId BESTAATNIET } | Should -Throw '*niet gevonden*'
    }
}