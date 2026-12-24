# Startpagina van de LabForge-GUI.
# Regel: pagina's gebruiken ENKEL publieke LabForge-functies (gecontroleerd door Tests/Start-LFGui.Tests.ps1).

Add-PodeWebPage -Name 'Home' -Path '/' -Title 'LabForge' -HomePage -Content @(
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