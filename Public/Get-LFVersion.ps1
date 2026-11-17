function Get-LFVersion {
    <#
    .SYNOPSIS
        Geeft de geladen LabForge-versie terug.
    .EXAMPLE
        Get-LFVersion
    #>
    [CmdletBinding()]
    [OutputType([version])]
    param()

    Write-LFLog -Message 'Versie opgevraagd' -Level Verbose
    (Get-Module -Name LabForge).Version
}
