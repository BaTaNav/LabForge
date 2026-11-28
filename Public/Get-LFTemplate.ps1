function Get-LFTemplate {
    <#
    .SYNOPSIS
        Lijst templates op of leest één template in (altijd gevalideerd).
    .DESCRIPTION
        Zonder parameters: alle geldige templates uit de templatemap (ongeldige geven een warning).
        Met -Name of -Path: die ene template; ongeldig = fout met de reden per veld.
        Het teruggegeven object krijgt een extra property Path.
    .PARAMETER Name
        Naam van de template (= bestandsnaam zonder .json).
    .PARAMETER Path
        Rechtstreeks pad naar een templatebestand.
    .PARAMETER TemplateRoot
        Map met templates. Standaard Templates/ in de modulemap.
    .EXAMPLE
        Get-LFTemplate
    .EXAMPLE
        Get-LFTemplate -Name ethical-hacking
    #>




    
}