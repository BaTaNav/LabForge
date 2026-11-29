BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'LabForge.psd1') -Force
    $script:Data = Join-Path $PSScriptRoot 'TestData' 'ClassLists'
}

Describe 'Import-LFClassList' {
    Context 'CSV' {
        It 'leest een geldige klaslijst' {
            $students = Import-LFClassList -Path (Join-Path $Data 'valid.csv')
            $students.Count          | Should -Be 3
            $students[0].StudentId   | Should -Be 'r0123456'
            $students[0].DisplayName | Should -Be 'Jan Peeters'
        }

        It 'leest het voorbeeld uit Examples/' {
            $students = Import-LFClassList -Path (Join-Path $PSScriptRoot '..' 'Examples' 'klaslijst-voorbeeld.csv')
            $students.Count | Should -Be 3
        }

        It 'leest een CSV met ; als scheidingsteken' {
            $students = Import-LFClassList -Path (Join-Path $Data 'valid-semicolon.csv') -Delimiter ';'
            $students.Count | Should -Be 2
        }

        It 'slaat lege rijen over met een warning' {
            $students = Import-LFClassList -Path (Join-Path $Data 'empty-rows.csv') -WarningVariable warnings -WarningAction SilentlyContinue
            $students.Count | Should -Be 2
            $warnings.Count | Should -Be 1
        }

        It 'weigert dubbele StudentId' {
            { Import-LFClassList -Path (Join-Path $Data 'duplicate-id.csv') } | Should -Throw '*dubbel*'
        }

        It 'weigert ongeldige tekens in StudentId' {
            { Import-LFClassList -Path (Join-Path $Data 'invalid-chars.csv') } | Should -Throw '*ongeldig*'
        }

        It 'meldt een ontbrekende kolom' {
            { Import-LFClassList -Path (Join-Path $Data 'missing-column.csv') } | Should -Throw "*kolom 'StudentId'*"
        }

        It 'geeft enkel een warning bij dubbele namen' {
            $students = Import-LFClassList -Path (Join-Path $Data 'duplicate-name.csv') -WarningVariable warnings -WarningAction SilentlyContinue
            $students.Count | Should -Be 2
            $warnings.Count | Should -Be 1
        }
    }