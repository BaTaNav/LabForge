BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..' 'LabForge.psd1') -Force
    $script:ConfigPath = Join-Path $PSScriptRoot '..' 'Config' 'labforge.config.json'

    # Hulpfunctie: kopie van de echte config aanpassen en wegschrijven in TestDrive
    function New-TestConfig {
        param([scriptblock]$Change, [string]$Name)
        $cfg = Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json
        & $Change $cfg
        $path = Join-Path $TestDrive "$Name.json"
        $cfg | ConvertTo-Json -Depth 10 | Set-Content -Path $path
        $path
    }
}