#Requires -Modules Pester
BeforeDiscovery {
    $root  = Split-Path $PSScriptRoot -Parent
    $files = Get-ChildItem -Path $root -Filter '*.ps1' -Recurse |
        Where-Object { $_.FullName -match '[\\/](Public|Private|Providers)[\\/]' }
}

BeforeAll {
    $root = Split-Path $PSScriptRoot -Parent
    Import-Module (Join-Path $root 'LabForge.psd1') -Force
}

Describe 'LabForge module' {
    It 'Manifest is geldig' {
        { Test-ModuleManifest (Join-Path $root 'LabForge.psd1') } | Should -Not -Throw
    }

    It 'Exporteert Get-LFVersion' {
        Get-Command -Module LabForge -Name Get-LFVersion | Should -Not -BeNullOrEmpty
    }
}

Describe 'Structuurregels' {
    It '<_.Name>: één functie per bestand, naam = bestandsnaam, prefix LF' -ForEach $files {
        $ast   = [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$null)
        $funcs = $ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)

        $funcs.Count   | Should -Be 1
        $funcs[0].Name | Should -Be $_.BaseName
        $funcs[0].Name | Should -Match '^[A-Z][a-z]+-LF'
    }
}