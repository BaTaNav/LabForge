BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'LabForge.psd1') -Force
    $script:Data = Join-Path $PSScriptRoot 'TestData' 'ClassLists'
}