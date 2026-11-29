function Invoke-LFProvider {
    <#
    .SYNOPSIS
        Roept een operatie (Test/New/Get/Remove) van een provider aan.
    .DESCRIPTION
        De core roept providers ENKEL via deze functie aan, nooit rechtstreeks.
    .EXAMPLE
        Invoke-LFProvider -Provider (Get-LFProvider HyperV) -Operation Get -Parameters @{ HostConfig = $h; SessionId = 'S1' }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$Provider,

        [Parameter(Mandatory)]
        [ValidateSet('Test', 'New', 'Get', 'Remove')]
        [string]$Operation,

        [hashtable]$Parameters = @{}
    )

    $commandName = $Provider.commands.$Operation
    Write-Verbose "Provider $($Provider.name): $Operation -> $commandName"
    & $commandName @Parameters
}