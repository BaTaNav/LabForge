# PoC 4a - Pode.Web: webgebaseerde GUI
Import-Module Pode.Web
$modulePath = Join-Path $PSScriptRoot '..\..\LabForge.psd1' | Resolve-Path

Start-PodeServer {
    Add-PodeEndpoint -Address localhost -Port 8080 -Protocol Http
    Import-PodeModule -Path $modulePath          # module beschikbaar in Pode-runspaces

    Use-PodeWebTemplates -Title 'LabForge PoC' -Theme Dark

    Add-PodeWebPage -Name 'Home' -Icon 'Home' -ScriptBlock {
        New-PodeWebCard -Content @(
            New-PodeWebButton -Name 'Test' -ScriptBlock {
                $versie = Get-LFVersion
                Start-Sleep -Seconds 5                # simuleert een trage uitrol
                Show-PodeWebToast -Message "LabForge $versie - klaar na 5 s"
            }
        )
    }
}