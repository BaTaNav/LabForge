# Startpagina van de LabForge-GUI (Pode.Web 0.8.3).
# Regel: pagina's gebruiken ENKEL publieke LabForge-functies (gecontroleerd door Tests/Start-LFGui.Tests.ps1).

Set-PodeWebHomePage -Title 'LabForge' -Layouts @(
    New-PodeWebCard -Name 'Over LabForge' -Content @(
        New-PodeWebText -Value 'Identieke labo-omgevingen per student uitrollen, controleren en opruimen.'
    )
    New-PodeWebCard -Name 'Versie' -Content @(
        New-PodeWebButton -Name 'Toon versie' -ScriptBlock {
            $version = Get-LFVersion
            Show-PodeWebToast -Message "LabForge $version"
        }
    )
)