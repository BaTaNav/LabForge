BeforeAll {
    . "$PSScriptRoot/../Private/Get-LFPortAssignment.ps1"
}

Describe 'Get-LFPortAssignment' {
    It 'geeft elke student een unieke poort binnen het bereik' {
        $ids = 1..30 | ForEach-Object { 'student{0:D2}' -f $_ }
        $r = Get-LFPortAssignment -StudentId $ids -RangeStart 50000 -RangeEnd 50100
        $ports = $r | ForEach-Object { $_.Ports }

        $r.Count | Should -Be 30
        ($ports | Select-Object -Unique).Count | Should -Be 30
        $ports | ForEach-Object {
            $_ | Should -BeGreaterOrEqual 50000
            $_ | Should -BeLessOrEqual 50100
        }
    }

    It 'ondersteunt meerdere poorten per student' {
        $ids = 1..10 | ForEach-Object { "s$_" }
        $r = Get-LFPortAssignment -StudentId $ids -RangeStart 50000 -RangeEnd 50100 -PortsPerStudent 3
        $ports = $r | ForEach-Object { $_.Ports }

        $r | ForEach-Object { $_.Ports.Count | Should -Be 3 }
        ($ports | Select-Object -Unique).Count | Should -Be 30
    }

    It 'slaat uitgesloten poorten over' {
        $r = Get-LFPortAssignment -StudentId 's1' -RangeStart 50000 -RangeEnd 50010 -ExcludePort 50000, 50001
        $r.Ports[0] | Should -Be 50002
    }

    It 'gooit een fout als het bereik te klein is' {
        { Get-LFPortAssignment -StudentId 's1', 's2', 's3', 's4' -RangeStart 50000 -RangeEnd 50002 } |
            Should -Throw '*te klein*'
    }

    It 'gooit een fout bij dubbele student-id (hoofdletterongevoelig)' {
        { Get-LFPortAssignment -StudentId 'jan', 'piet', 'JAN' -RangeStart 50000 -RangeEnd 50100 } |
            Should -Throw '*Dubbele*'
    }

    It 'gooit een fout als einde voor begin ligt' {
        { Get-LFPortAssignment -StudentId 's1' -RangeStart 50100 -RangeEnd 50000 } |
            Should -Throw '*Ongeldig poortbereik*'
    }
}