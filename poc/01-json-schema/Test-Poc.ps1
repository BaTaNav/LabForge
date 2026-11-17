# PoC 1 - templateformaat vergelijken
Set-Location $PSScriptRoot

Write-Host "`n=== JSON + schema: geldig ===" -ForegroundColor Cyan
Test-Json -Path .\lab.json -SchemaFile .\lab.schema.json

Write-Host "`n=== JSON + schema: ongeldig ===" -ForegroundColor Cyan
try {
    Test-Json -Path .\lab-invalid.json -SchemaFile .\lab.schema.json -ErrorAction Stop
}
catch {
    Write-Host "Fout: $($_.Exception.Message)" -ForegroundColor Yellow
}

Write-Host "`n=== PSD1 ===" -ForegroundColor Cyan
$psd = Import-PowerShellDataFile .\lab.psd1
$psd.machines[0]
Write-Host "Geen ingebouwde schemavalidatie -> alles manueel controleren" -ForegroundColor Yellow

Write-Host "`n=== YAML ===" -ForegroundColor Cyan
if (Get-Module -ListAvailable powershell-yaml) {
    Import-Module powershell-yaml
    (Get-Content .\lab.yaml -Raw | ConvertFrom-Yaml).machines[0]
}
else {
    Write-Host "Module 'powershell-yaml' niet aanwezig -> externe dependency nodig" -ForegroundColor Yellow
}