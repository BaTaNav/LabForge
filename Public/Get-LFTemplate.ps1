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
        Map met templates. Standaard Paths.Templates uit de config.
    .EXAMPLE
        Get-LFTemplate
    .EXAMPLE
        Get-LFTemplate -Name ethical-hacking
    #>

    [CmdletBinding(DefaultParameterSetName = 'ByName')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(ParameterSetName = 'ByName', Position = 0)]
        [ValidatePattern('^[a-z0-9-]{1,30}$')]
        [string]$Name,

        [Parameter(Mandatory, ParameterSetName = 'ByPath')]
        [ValidateScript({ Test-Path -Path $_ -PathType Leaf })]
        [string]$Path,

        [Parameter(ParameterSetName = 'ByName')]
        [ValidateScript({ Test-Path -Path $_ -PathType Container })]
        [string]$TemplateRoot
    )
    if ($PSCmdlet.ParameterSetName -eq 'ByPath') {
        $files = @(Get-Item -Path $Path)
    }
    else {
        
        if (-not $TemplateRoot) {
            $TemplateRoot = (Get-LFConfig).Paths.Templates
        }
        $filter = if ($Name) { "$Name.json" } else { '*.json' }
        $files = @(Get-ChildItem -Path $TemplateRoot -Filter $filter -File)

        if ($Name -and $files.Count -eq 0) {
            throw "Template '$Name' niet gevonden in '$TemplateRoot'."
        }
    }

    # Eén specifieke template gevraagd? Dan is ongeldig een fout, anders een warning.
    $single = ($PSCmdlet.ParameterSetName -eq 'ByPath') -or $Name

    foreach ($file in $files) {
        $result = Test-LFTemplate -Path $file.FullName

        if (-not $result.IsValid) {
            $message = "Template '$($file.Name)' is ongeldig:$([Environment]::NewLine) - " +
                ($result.Errors -join "$([Environment]::NewLine) - ")
            if ($single) { throw $message }
            Write-Warning $message
            continue
        }

        $template = Get-Content -Path $file.FullName -Raw | ConvertFrom-Json
        $template | Add-Member -NotePropertyName Path -NotePropertyValue $file.FullName -PassThru
    }




}