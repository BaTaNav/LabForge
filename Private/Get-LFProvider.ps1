function Get-LFProvider {
    <#
    .SYNOPSIS
        Laadt en controleert een provider (Providers/<Naam>/provider.json).
    .DESCRIPTION
        Een provider moet 4 functies leveren: Test, New, Get, Remove.
        Elke functie moet de parameters uit het contract hieronder hebben.
        Zo kent de core enkel "sessie" en "student" en niets Hyper-V-specifieks.
    .PARAMETER Name
        Naam van de provider, bv. HyperV.
    .PARAMETER ProviderRoot
        Map met providers. Standaard Providers/ in de modulemap.
    .EXAMPLE
        $provider = Get-LFProvider -Name HyperV
    #>
    
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidatePattern('^[A-Za-z0-9]+$')]
        [string]$Name,

        [string]$ProviderRoot = (Join-Path $script:LFModuleRoot 'Providers')
    )