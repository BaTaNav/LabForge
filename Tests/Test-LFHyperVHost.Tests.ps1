BeforeAll {
    . "$PSScriptRoot/../Providers/HyperV/Test-LFHyperVHost.ps1"

    $hostConfig = [pscustomobject]@{
        Name = 'LF-HV01'; ComputerName = 'LF-HV01'; Provider = 'HyperV'
        ImageRoot = 'C:\LabForge\Base'; SessionRoot = 'C:\LabForge\Sessions'
    }
    $template = [pscustomobject]@{
        name     = 'test'
        machines = @(
            [pscustomobject]@{ name = 'kali';   cpu = 2; memoryMB = 4096; image = 'kali-base.vhdx' }
            [pscustomobject]@{ name = 'target'; cpu = 1; memoryMB = 2048; image = 'target-base.vhdx' }
        )
    }
}

Describe 'Test-LFHyperVHost' {
    BeforeEach {
        $script:facts = [pscustomobject]@{
            PSVersion = '7.4.6'; VmmsStatus = 'Running'; HyperVAccess = $true; HyperVError = $null
            LogicalProcessors = 8; FreeMemoryMB = 16000; SessionRootFreeGB = 80
            MissingImages = @(); UsedPorts = @(5985, 40005)
        }
        Mock Invoke-Command { $script:facts }
    }

    It 'slaagt als alles in orde is' {
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 2 -Ports 40000, 40001
        $r.Passed | Should -BeTrue
        $r.Checks.Status | Should -Not -Contain 'Error'
    }

    It 'meldt te weinig geheugen' {
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 3
        $r.Passed | Should -BeFalse
        ($r.Checks | Where-Object Name -eq 'Geheugen').Status | Should -Be 'Error'
    }

        It 'rekent overhead per VM en reserve voor de host mee (grensgeval)' {
        # Per student: 4096 + 2048 + 2 x 64 overhead = 6272 MB; 2 studenten + 1024 reserve = 13568 MB
        $script:facts.FreeMemoryMB = 13568
        $ok = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 2
        ($ok.Checks | Where-Object Name -eq 'Geheugen').Status | Should -Be 'OK'

        $script:facts.FreeMemoryMB = 13567
        $tooLittle = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 2
        ($tooLittle.Checks | Where-Object Name -eq 'Geheugen').Status | Should -Be 'Error'
        ($tooLittle.Checks | Where-Object Name -eq 'Geheugen').Message | Should -BeLike '*13568 MB nodig*reserve host*'
    }

    It 'gebruikt meegegeven overhead en reserve' {
        $script:facts.FreeMemoryMB = 12288
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 2 -MemoryOverheadMB 0 -MemoryReserveMB 0
        ($r.Checks | Where-Object Name -eq 'Geheugen').Status | Should -Be 'OK'
    }


    It 'meldt ontbrekende basis-images' {
        $script:facts.MissingImages = @('kali-base.vhdx')
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 1
        ($r.Checks | Where-Object Name -eq 'Images').Message | Should -BeLike '*kali-base.vhdx*'
        $r.Passed | Should -BeFalse
    }

    It 'meldt poorten die al in gebruik zijn' {
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 1 -Ports 40004, 40005
        ($r.Checks | Where-Object Name -eq 'Poorten').Message | Should -BeLike '*40005*'
        $r.Passed | Should -BeFalse
    }

    It 'meldt een gestopte Hyper-V-service' {
        $script:facts.VmmsStatus = 'Stopped'
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 1
        ($r.Checks | Where-Object Name -eq 'HyperVService').Status | Should -Be 'Error'
    }

    It 'geeft enkel een warning bij veel vCPUs' {
        $script:facts.LogicalProcessors = 2
        $script:facts.FreeMemoryMB = 64000
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 3
        ($r.Checks | Where-Object Name -eq 'CPU').Status | Should -Be 'Warning'
        $r.Passed | Should -BeTrue
    }

    It 'meldt een ontbrekend PS7-endpoint maar doet de andere checks' {
        Mock Invoke-Command -ParameterFilter { $ConfigurationName -eq 'PowerShell.7' } { throw 'endpoint niet gevonden' }
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 1
        ($r.Checks | Where-Object Name -eq 'PowerShell7').Status | Should -Be 'Error'
        ($r.Checks | Where-Object Name -eq 'Geheugen').Status | Should -Be 'OK'
    }

    It 'geeft een resultaat (geen exception) als de host onbereikbaar is' {
        Mock Invoke-Command { throw 'WinRM cannot complete the operation' }
        $r = Test-LFHyperVHost -HostConfig $hostConfig -Template $template -StudentCount 1
        $r.Passed | Should -BeFalse
        $r.Checks.Count | Should -Be 1
        $r.Checks[0].Name | Should -Be 'Bereikbaar'
    }

    It 'gebruikt geen remoting voor localhost' {
        $local = [pscustomobject]@{
            Name = 'Local'; ComputerName = 'localhost'; Provider = 'HyperV'
            ImageRoot = 'C:\LabForge\Base'; SessionRoot = 'C:\LabForge\Sessions'
        }
        $null = Test-LFHyperVHost -HostConfig $local -Template $template -StudentCount 1
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { -not $ComputerName }
    }
}