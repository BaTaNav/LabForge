BeforeAll {
    . "$PSScriptRoot/../Private/Invoke-LFHostCommand.ps1"
    . "$PSScriptRoot/../Providers/HyperV/Get-LFHyperVLab.ps1"
    . "$PSScriptRoot/../Providers/HyperV/Remove-LFHyperVStudentNetwork.ps1"
    . "$PSScriptRoot/../Providers/HyperV/Remove-LFHyperVLab.ps1"

    # Stubs: zo kunnen de tests ook draaien zonder Hyper-V/DHCP-module
    function Get-VM { [CmdletBinding()] param($Name) }
    function Stop-VM { [CmdletBinding()] param($VM, [switch]$TurnOff, [switch]$Force) }
    function Remove-VM { [CmdletBinding()] param($VM, [switch]$Force) }
    function Get-DhcpServerv4Scope { [CmdletBinding()] param() }
    function Remove-DhcpServerv4Scope { [CmdletBinding()] param($ScopeId, [switch]$Force) }
    function Get-NetNatStaticMapping { [CmdletBinding()] param($NatName) }
    function Remove-NetNatStaticMapping { [CmdletBinding(SupportsShouldProcess)] param([Parameter(ValueFromPipeline)]$InputObject) }
}

Describe 'Remove-LFHyperVLab' {
    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid())
        New-Item -ItemType Directory -Path (Join-Path $root 'S1/student01'), (Join-Path $root 'S1/student02'), (Join-Path $root 'S1/_manifest') -Force | Out-Null
        $hostConfig = [pscustomobject]@{ Name = 'Local'; ComputerName = 'localhost'; SessionRoot = $root }

        $script:vms = @(
            [pscustomobject]@{ Name = 'LF-S1-student01-alpine';       Notes = 'LabForge;session=S1;student=student01';   State = 'Running' }
            [pscustomobject]@{ Name = 'LF-S1-student01-alpine-kopie'; Notes = '';                                        State = 'Running' }
            [pscustomobject]@{ Name = 'LF-S10-student01-alpine';      Notes = 'LabForge;session=S10;student=student01';  State = 'Running' }
            [pscustomobject]@{ Name = 'LF-S1-student01-extra';        Notes = 'LabForge;session=S1;student=student01;x'; State = 'Off' }
            [pscustomobject]@{ Name = 'LF-S1-student02-alpine';       Notes = 'LabForge;session=S1;student=student02';   State = 'Off' }
        )
        Mock Get-VM { $script:vms }
        Mock Stop-VM { }
        Mock Remove-VM { }
        Mock Get-DhcpServerv4Scope { }
        Mock Get-LFHyperVLab {
            [pscustomobject]@{ Type = 'VMSwitch'; Name = 'LF-S1-student01-net'; SessionId = 'S1'; StudentId = 'student01' }
            [pscustomobject]@{ Type = 'VMSwitch'; Name = 'LF-S1-student02-net'; SessionId = 'S1'; StudentId = 'student02' }
        }
        Mock Remove-LFHyperVStudentNetwork { [pscustomobject]@{ Removed = $true; Reason = $null } }
    }

    It 'verwijdert enkel VMs met exact de markering van de sessie' {
        $null = Remove-LFHyperVLab -HostConfig $hostConfig -SessionId S1 -Confirm:$false
        Should -Invoke Remove-VM -Times 2 -Exactly
        Should -Invoke Remove-VM -Times 0 -Exactly -ParameterFilter {
            $VM.Name -in @('LF-S1-student01-alpine-kopie', 'LF-S10-student01-alpine', 'LF-S1-student01-extra')
        }
    }

    It 'stopt enkel VMs die nog draaien' {
        $null = Remove-LFHyperVLab -HostConfig $hostConfig -SessionId S1 -Confirm:$false
        Should -Invoke Stop-VM -Times 1 -Exactly -ParameterFilter { $VM.Name -eq 'LF-S1-student01-alpine' }
    }

    It 'verwijdert de schijven maar niet de manifestmap' {
        $null = Remove-LFHyperVLab -HostConfig $hostConfig -SessionId S1 -Confirm:$false
        Test-Path (Join-Path $root 'S1/student01') | Should -BeFalse
        Test-Path (Join-Path $root 'S1/student02') | Should -BeFalse
        Test-Path (Join-Path $root 'S1/_manifest') | Should -BeTrue
    }

    It 'laat de schijven staan als de VM van die student niet weg kan' {
        Mock Remove-VM { if ($VM.Name -eq 'LF-S1-student02-alpine') { throw 'VM in gebruik' } }
        $r = Remove-LFHyperVLab -HostConfig $hostConfig -SessionId S1 -Confirm:$false
        ($r | Where-Object { $_.Type -eq 'VM' -and $_.StudentId -eq 'student02' }).Removed | Should -BeFalse
        Test-Path (Join-Path $root 'S1/student02') | Should -BeTrue
        Test-Path (Join-Path $root 'S1/student01') | Should -BeFalse
    }

    It 'verwijdert het netwerk van elke student' {
        $null = Remove-LFHyperVLab -HostConfig $hostConfig -SessionId S1 -Confirm:$false
        Should -Invoke Remove-LFHyperVStudentNetwork -Times 1 -Exactly -ParameterFilter { $StudentId -eq 'student01' }
        Should -Invoke Remove-LFHyperVStudentNetwork -Times 1 -Exactly -ParameterFilter { $StudentId -eq 'student02' }
    }

    It 'ruimt achtergebleven DHCP-scopes van deze sessie op, en enkel die' {
        Mock Get-DhcpServerv4Scope {
            [pscustomobject]@{ Name = 'LF-S1-student03-net';  Description = 'LabForge;session=S1;student=student03';  ScopeId = '172.30.5.0' }
            [pscustomobject]@{ Name = 'LF-S10-student01-net'; Description = 'LabForge;session=S10;student=student01'; ScopeId = '172.30.6.0' }
        }
        Mock Remove-DhcpServerv4Scope { }
        Mock Get-NetNatStaticMapping { }
        $null = Remove-LFHyperVLab -HostConfig $hostConfig -SessionId S1 -Confirm:$false
        Should -Invoke Remove-DhcpServerv4Scope -Times 1 -Exactly -ParameterFilter { $ScopeId -eq '172.30.5.0' }
    }

    It 'doet niets met -WhatIf' {
        Remove-LFHyperVLab -HostConfig $hostConfig -SessionId S1 -WhatIf
        Should -Invoke Remove-VM -Times 0 -Exactly
        Should -Invoke Remove-LFHyperVStudentNetwork -Times 0 -Exactly
        Test-Path (Join-Path $root 'S1/student01') | Should -BeTrue
    }
}