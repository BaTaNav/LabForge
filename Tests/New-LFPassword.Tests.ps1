BeforeAll {
    . "$PSScriptRoot/../Private/New-LFPassword.ps1"
}

Describe 'New-LFPassword' {
    It 'heeft standaard lengte 16' {
        (New-LFPassword).Length | Should -Be 16
    }

    It 'respecteert -Length <Length>' -ForEach @(
        @{ Length = 12 }, @{ Length = 32 }, @{ Length = 128 }
    ) {
        (New-LFPassword -Length $Length).Length | Should -Be $Length
    }

    It 'weigert een te korte lengte' {
        { New-LFPassword -Length 8 } | Should -Throw
    }

    It 'bevat altijd elke tekenklasse' {
        1..50 | ForEach-Object {
            $pw = New-LFPassword -Length 12
            $pw | Should -MatchExactly '[A-Z]'
            $pw | Should -MatchExactly '[a-z]'
            $pw | Should -Match '[0-9]'
            $pw | Should -Match '[^A-Za-z0-9]'
        }
    }

    It 'bevat geen verwarrende of problematische tekens' {
        1..50 | ForEach-Object {
            New-LFPassword | Should -Not -MatchExactly '[0O1lI"'',<>&$]'
        }
    }

    It 'genereert telkens een ander wachtwoord' {
        $pws = 1..100 | ForEach-Object { New-LFPassword }
        ($pws | Select-Object -Unique).Count | Should -Be 100
    }
}