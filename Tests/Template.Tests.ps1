BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'LabForge.psd1') -Force
    $script:ValidPath   = Join-Path $PSScriptRoot '..' 'Templates' 'ethical-hacking.json'
    $script:InvalidRoot = Join-Path $PSScriptRoot 'TestData' 'Templates'
    $script:TemplateRoot = Join-Path $PSScriptRoot '..' 'Templates'
}

Describe 'Test-LFTemplate' {
    It 'keurt ethical-hacking.json goed' {
        $result = Test-LFTemplate -Path $ValidPath
        $result.IsValid | Should -BeTrue
        $result.Errors  | Should -BeNullOrEmpty
        $result.Name    | Should -Be 'ethical-hacking'
    }

    It 'keurt <Name> af' -ForEach @(
        Get-ChildItem -Path (Join-Path $PSScriptRoot 'TestData' 'Templates') -Filter 'invalid-*.json' |
            ForEach-Object { @{ Name = $_.Name; FullName = $_.FullName } }
    ) {
        $result = Test-LFTemplate -Path $FullName
        $result.IsValid | Should -BeFalse
        $result.Errors  | Should -Not -BeNullOrEmpty
    }

    It 'noemt het veld bij een schemafout' {
        $result = Test-LFTemplate -Path (Join-Path $InvalidRoot 'invalid-bad-memory.json')
        ($result.Errors -join ' ') | Should -BeLike '*memoryMB*'
    }

    It 'meldt dubbele machinenamen' {
        $result = Test-LFTemplate -Path (Join-Path $InvalidRoot 'invalid-duplicate-machine.json')
        ($result.Errors -join ' ') | Should -BeLike "*'kali'*uniek*"
    }

    It 'werkt via de pipeline' {
        $files   = Get-ChildItem -Path $InvalidRoot -Filter 'invalid-*.json'
        $results = $files | Test-LFTemplate
        $results.Count | Should -Be $files.Count
    }

    It 'weigert een niet-bestaand pad (parametervalidatie)' {
        { Test-LFTemplate -Path 'C:\bestaat\niet.json' } | Should -Throw
    }
}

Describe 'Get-LFTemplate' {
    It 'leest een template op naam en voegt Path toe' {
        $template = Get-LFTemplate -Name 'ethical-hacking' -TemplateRoot $TemplateRoot
        $template.name           | Should -Be 'ethical-hacking'
        $template.machines.Count | Should -Be 2
        $template.Path           | Should -Exist
    }

    It 'geeft een fout als de naam niet bestaat' {
        { Get-LFTemplate -Name 'bestaat-niet' -TemplateRoot $TemplateRoot } | Should -Throw '*niet gevonden*'
    }

    It 'geeft een fout bij een ongeldige template via -Path' {
        { Get-LFTemplate -Path (Join-Path $InvalidRoot 'invalid-bad-memory.json') } | Should -Throw '*ongeldig*'
    }

    It 'slaat ongeldige templates over bij oplijsten (met warning)' {
        Copy-Item -Path $ValidPath -Destination $TestDrive
        Copy-Item -Path (Join-Path $InvalidRoot 'invalid-bad-memory.json') -Destination $TestDrive

        $templates = Get-LFTemplate -TemplateRoot $TestDrive -WarningVariable warnings -WarningAction SilentlyContinue
        @($templates).Count | Should -Be 1
        $templates.name     | Should -Be 'ethical-hacking'
        $warnings.Count     | Should -Be 1
    }
}