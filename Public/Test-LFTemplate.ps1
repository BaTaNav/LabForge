function Test-LFTemplate {
    <#
    .SYNOPSIS
        Valideert een labotemplate (JSON) tegen het schema en extra regels.
    .DESCRIPTION
        Geeft een object terug met IsValid en Errors (per fout het veld waar het misloopt).
        Gooit zelf geen fout. Extra regels bovenop het schema:
         - bestandsnaam moet gelijk zijn aan "name"
         - machinenamen uniek
         - geen dubbele poort/protocol per machine
    .PARAMETER Path
        Pad naar het templatebestand. Ook via de pipeline (bv. Get-ChildItem).
    .EXAMPLE
        Test-LFTemplate -Path .\Templates\ethical-hacking.json
    .EXAMPLE
        Get-ChildItem .\Templates\*.json | Test-LFTemplate
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [ValidateScript({ Test-Path -Path $_ -PathType Leaf })]
        [string]$Path
    )

    begin {
        $schemaFile = Join-Path $script:LFModuleRoot 'Schemas/labtemplate.schema.json'
    }

    process {
        $fullPath = (Resolve-Path -Path $Path).Path
        $problems = [System.Collections.Generic.List[string]]::new()
        $templateName = $null

        $raw = Get-Content -Path $fullPath -Raw -ErrorAction Stop
        $schemaErrors = $null
        $schemaOk = Test-Json -Json $raw -SchemaFile $schemaFile -ErrorVariable schemaErrors -ErrorAction SilentlyContinue

        if (-not $schemaOk) {
            foreach ($schemaError in $schemaErrors) {
                $problems.Add($schemaError.Exception.Message)
            }
        }
        else {
            $template = $raw | ConvertFrom-Json
            $templateName = $template.name

            $fileName = [System.IO.Path]::GetFileNameWithoutExtension($fullPath)
            if ($template.name -ne $fileName) {
                $problems.Add("name '$($template.name)' moet gelijk zijn aan de bestandsnaam '$fileName'.")
            }

            $duplicateMachines = $template.machines | Group-Object -Property name | Where-Object Count -gt 1
            foreach ($duplicate in $duplicateMachines) {
                $problems.Add("machines.name '$($duplicate.Name)' komt $($duplicate.Count) keer voor (moet uniek zijn).")
            }

            foreach ($machine in $template.machines) {
                # ports is optioneel: onder StrictMode eerst checken of de property bestaat
                $ports = if ($machine.PSObject.Properties['ports']) { $machine.ports } else { @() }
                $duplicatePorts = $ports |
                    Group-Object -Property { "$($_.internalPort)/$($_.protocol)" } |
                    Where-Object Count -gt 1
                foreach ($duplicate in $duplicatePorts) {
                    $problems.Add("machines['$($machine.name)'].ports: poort $($duplicate.Name) staat dubbel.")
                }
            }
        }




        [pscustomobject]@{
            Path    = $fullPath
            Name    = $templateName
            IsValid = ($problems.Count -eq 0)
            Errors  = $problems.ToArray()
        }
    }
        

}
