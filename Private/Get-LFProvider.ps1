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

    # Contract: verplichte parameters per operatie
    $contract = @{
        Test   = 'HostConfig', 'Template', 'StudentCount', 'Credential', 'Ports'
        New    = 'HostConfig', 'SessionId', 'Student', 'Template', 'Ports', 'Password', 'Credential'
        Get    = 'HostConfig', 'SessionId', 'Credential'
                Remove = 'HostConfig', 'SessionId', 'Credential', 'Manifest'
    }

    $manifestPath = Join-Path $ProviderRoot "$Name/provider.json"
    if (-not (Test-Path -Path $manifestPath -PathType Leaf)) {
        $available = (@(Get-ChildItem -Path $ProviderRoot -Directory) | ForEach-Object Name) -join ', '
        throw "Provider '$Name' niet gevonden. Beschikbaar: $available"
    }

    $raw = Get-Content -Path $manifestPath -Raw -ErrorAction Stop
    $schemaFile = Join-Path $script:LFModuleRoot 'Schemas/provider.schema.json'
    $schemaErrors = $null
    if (-not (Test-Json -Json $raw -SchemaFile $schemaFile -ErrorVariable schemaErrors -ErrorAction SilentlyContinue)) {
        throw "provider.json van '$Name' is ongeldig: $(($schemaErrors | ForEach-Object { $_.Exception.Message }) -join '; ')"
    }
    $manifest = $raw | ConvertFrom-Json

    foreach ($operation in $contract.Keys) {
        $commandName = $manifest.commands.$operation
        $command = Get-Command -Name $commandName -ErrorAction SilentlyContinue
        if (-not $command) {
            throw "Provider '$Name': functie '$commandName' ($operation) bestaat niet."
        }
        $missing = @($contract[$operation] | Where-Object { $_ -notin $command.Parameters.Keys })
        if ($missing.Count -gt 0) {
            throw "Provider '$Name': '$commandName' mist parameter(s): $($missing -join ', ')"
        }
    }

    $manifest
}