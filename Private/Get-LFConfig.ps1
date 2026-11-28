function Get-LFConfig {
    <#
    .SYNOPSIS
        Leest labforge.config.json in en valideert het tegen het schema.
    .PARAMETER Path
        Pad naar het configbestand. Standaard Config/labforge.config.json in de modulemap.
    .EXAMPLE
        $config = Get-LFConfig
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateScript({ Test-Path -Path $_ -PathType Leaf })]
        [string]$Path = (Join-Path $script:LFModuleRoot 'Config/labforge.config.json')
    )
    
    if (-not (Test-Path -Path $Path -PathType Leaf)) {
        throw "Configuratie '$Path' niet gevonden. Kopieer Config/labforge.config.example.json naar Config/labforge.config.json en vul aan."
    }

    $schemaFile = Join-Path $script:LFModuleRoot 'Schemas/labforge.config.schema.json'
    $raw = Get-Content -Path $Path -Raw -ErrorAction Stop

    # 1. Schemavalidatie (types, verplichte velden, bereiken)
    $schemaErrors = $null
    $isValid = Test-Json -Json $raw -SchemaFile $schemaFile -ErrorVariable schemaErrors -ErrorAction SilentlyContinue
    if (-not $isValid) {
        $details = ($schemaErrors | ForEach-Object { " - $($_.Exception.Message)" }) -join [Environment]::NewLine
        throw "Configuratie '$Path' is ongeldig:$([Environment]::NewLine)$details"
    }

    $config = $raw | ConvertFrom-Json

    # 2. Checks die een JSON-schema niet kan uitdrukken
    if ($config.Ports.End -le $config.Ports.Start) {
        throw "Configuratie '$Path': Ports.End ($($config.Ports.End)) moet groter zijn dan Ports.Start ($($config.Ports.Start))."
    }
    $duplicateHosts = @($config.Hosts | Group-Object -Property Name | Where-Object Count -gt 1)
    if ($duplicateHosts.Count -gt 0) {
        throw "Configuratie '$Path': dubbele hostnaam: $($duplicateHosts.Name -join ', ')"
    }

    # 3. Relatieve paden omzetten naar absolute paden t.o.v. de modulemap
    foreach ($key in 'Templates', 'Logs') {
        if (-not [System.IO.Path]::IsPathRooted($config.Paths.$key)) {
            $config.Paths.$key = Join-Path $script:LFModuleRoot $config.Paths.$key
        }
    }

    $config
}