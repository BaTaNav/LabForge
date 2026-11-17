# PoC 4b - WinForms: klassieke desktop-GUI
Add-Type -AssemblyName System.Windows.Forms
Import-Module (Join-Path $PSScriptRoot '..\..\LabForge.psd1') -Force

$form = New-Object System.Windows.Forms.Form
$form.Text = 'LabForge PoC'
$form.Size = New-Object System.Drawing.Size(300, 150)

$button = New-Object System.Windows.Forms.Button
$button.Text = 'Test'
$button.Location = New-Object System.Drawing.Point(100, 40)
$button.Add_Click({
    $versie = Get-LFVersion
    Start-Sleep -Seconds 5                            # simuleert een trage uitrol
    [System.Windows.Forms.MessageBox]::Show("LabForge $versie - klaar na 5 s") | Out-Null
})

$form.Controls.Add($button)
[void]$form.ShowDialog()