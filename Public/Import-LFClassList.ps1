function Import-LFClassList {
    <#
    .SYNOPSIS
    Leest een klaslijst (csv) in of genereert N studenten (Studnt01...StudentN).
    .DESCRIPTION
            CSV-kolommen: StudentId (verplicht, wordt gebruikt in VM-namen) en Name (op de toegangsfiche).
        - Lege rijen worden overgeslagen (warning)
        - Ongeldige of dubbele StudentId = fout (alle fouten samen gemeld)
        - Dubbele Name = enkel warning (twee studenten kunnen dezelfde naam hebben)
    .PARAMETER Path
    Pad naar de CSV.
    .PARAMETER Delimiter
    ',' (standaard) of ';' (Excel met Belgische instellingen).
        .PARAMETER Count
        Aantal te genereren studenten (1-1000), als er geen klaslijst is.
    .PARAMETER Prefix
        Prefix voor gegenereerde namen. Standaard 'student'.
    .EXAMPLE
        Import-LFClassList -Path .\Examples\klaslijst-voorbeeld.csv
    .EXAMPLE
        Import-LFClassList -Count 25
    #>

    [CmdletBinding(DefaultParameterSetName = 'FromCsv')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ParameterSetName = 'FromCsv', Position = 0)]
        [ValidateScript({ Test-Path -Path $_ -PathType Leaf })]
        [string]$Path,

        [Parameter(ParameterSetName = 'FromCsv')]
        [ValidateSet(',', ';')]
        [string]$Delimiter = ',',

        [Parameter(Mandatory, ParameterSetName = 'FromCount')]
        [ValidateRange(1, 1000)]
        [int]$Count,

        [Parameter(ParameterSetName = 'FromCount')]
        [ValidatePattern('^[a-z]{1,10}$')]
        [string]$Prefix = 'student'
    )