BeforeAll {
    Import-Module "$PSScriptRoot/../LabForge.psd1" -Force
}

Describe 'Remove-LFLabSession' {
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
            [pscustomobject]@{ Session = [pscustomobject]@{ SessionId = 'S1'; Status = 'Deployed' }; Students = @() }
        }
        Mock Invoke-LFProvider -ModuleName LabForge -ParameterFilter { $Operation -eq 'Get' } {
            [pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student01-alpine'; SessionId = 'S1'; StudentId = 'student01' }
            [pscustomobject]@{ Type = 'VMSwitch'; Name = 'LF-S1-student01-net'; SessionId = 'S1'; StudentId = 'student01' }
        }
        Mock Invoke-LFProvider -ModuleName LabForge -ParameterFilter { $Operation -eq 'Remove' } {
            [pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student01-alpine'; StudentId = 'student01'; Removed = $true; Error = $null }
            [pscustomobject]@{ Type = 'Network'; Name = 'LF-S1-student01-net'; StudentId = 'student01'; Removed = $true; Error = $null }
        }
        Mock Set-LFSessionManifest -ModuleName LabForge { }
        Mock Invoke-LFHostCommand -ModuleName LabForge { }
        Mock Write-LFLog -ModuleName LabForge { }
    }

    It 'ruimt op en verwijdert daarna de sessiemap' {
        $r = Remove-LFLabSession -HostName LF-HV01 -SessionId S1 -Confirm:$false
        $r.Status | Should -Be 'Removed'
        $r.Removed | Should -Be 2
        Should -Invoke Set-LFSessionManifest -ModuleName LabForge -Times 1 -Exactly -ParameterFilter { $Status -eq 'Removing' }
        Should -Invoke Invoke-LFHostCommand -ModuleName LabForge -Times 1 -Exactly
    }

    It 'laat manifest en sessiemap staan als er iets niet weg kan' {
        Mock Invoke-LFProvider -ModuleName LabForge -ParameterFilter { $Operation -eq 'Remove' } {
            [pscustomobject]@{ Type = 'VM'; Name = 'LF-S1-student01-alpine'; StudentId = 'student01'; Removed = $false; Error = 'VM in gebruik' }
        }
        $r = Remove-LFLabSession -HostName LF-HV01 -SessionId S1 -Confirm:$false
        $r.Status | Should -Be 'PartiallyRemoved'
        $r.Failed[0].Error | Should -Be 'VM in gebruik'
        Should -Invoke Invoke-LFHostCommand -ModuleName LabForge -Times 0 -Exactly
    }

    It 'ruimt ook een sessie zonder manifest op (gevonden via de scan)' {
        Mock Get-LFSessionManifest -ModuleName LabForge { }
        $r = Remove-LFLabSession -HostName LF-HV01 -SessionId S1 -Confirm:$false
        $r.Status | Should -Be 'Removed'
        Should -Invoke Set-LFSessionManifest -ModuleName LabForge -Times 0 -Exactly
    }

    It 'vraagt de provider zonder tweede bevestiging' {
        $null = Remove-LFLabSession -HostName LF-HV01 -SessionId S1 -Confirm:$false
        Should -Invoke Invoke-LFProvider -ModuleName LabForge -Times 1 -Exactly -ParameterFilter {
            $Operation -eq 'Remove' -and $Parameters.Confirm -eq $false
        }
    }

    It 'doet niets met -WhatIf' {
        Remove-LFLabSession -HostName LF-HV01 -SessionId S1 -WhatIf
        Should -Invoke Invoke-LFProvider -ModuleName LabForge -Times 0 -Exactly -ParameterFilter { $Operation -eq 'Remove' }
        Should -Invoke Set-LFSessionManifest -ModuleName LabForge -Times 0 -Exactly
    }

    It 'gooit een fout voor een onbekende sessie' {
        Mock Get-LFSessionManifest -ModuleName LabForge { }
        Mock Invoke-LFProvider -ModuleName LabForge -ParameterFilter { $Operation -eq 'Get' } { }
        { Remove-LFLabSession -HostName LF-HV01 -SessionId BESTAATNIET -Confirm:$false } | Should -Throw '*niet gevonden*'
    }
}