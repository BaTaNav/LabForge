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
    
    # Enkel tekens die veilig zijn in Hyper-V-namen, bestandsnamen en Notes-markering
    $idPattern = '^[A-Za-z0-9-]{1,20}$'

    if ($PSCmdlet.ParameterSetName -eq 'FromCount') {
        $width = [Math]::Max(2, "$Count".Length)   # 25 -> student01, 150 -> student001
        foreach ($number in 1..$Count) {
            $id = $Prefix + "$number".PadLeft($width, '0')
            [pscustomobject]@{ StudentId = $id; DisplayName = $id }
        }
        return
    }

    $rows = @(Import-Csv -Path $Path -Delimiter $Delimiter)
    if ($rows.Count -eq 0) {
        throw "Klaslijst '$Path' bevat geen rijen."
    }

    $columns = $rows[0].PSObject.Properties.Name
    foreach ($column in 'StudentId', 'Name') {
        if ($column -notin $columns) {
            throw "Klaslijst '$Path': kolom '$column' ontbreekt (gevonden: $($columns -join ', ')). Tip: CSV uit Excel? Gebruik -Delimiter ';'."
        }
    }