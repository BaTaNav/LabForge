# Herbruikbare contracttest: draait automatisch voor ELKE map in Providers/.
BeforeDiscovery {
    $script:ProviderNames = (Get-ChildItem -Path (Join-Path $PSScriptRoot '..' 'Providers') -Directory).Name
}

BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'LabForge.psd1') -Force
}