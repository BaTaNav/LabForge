#Requires -Version 7.2
Set-StrictMode -Version Latest
$script:LFModuleRoot = $PSScriptRoot

# Volgorde: Private -> Providers -> Public (Public mag Private/Providers gebruiken)
$folders = @('Private', 'Providers', 'Public')

foreach ($folder in $folders) {
    $path = Join-Path $PSScriptRoot $folder
    if (-not (Test-Path $path)) { continue }

    foreach ($file in Get-ChildItem -Path $path -Filter '*.ps1' -Recurse) {
        try {
            . $file.FullName
        }
        catch {
            Write-Error "Kon $($file.FullName) niet laden: $($_.Exception.Message)"
        }
    }
}

# Enkel functies uit Public/ exporteren (bestandsnaam = functienaam)
$public = Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' -Recurse
Export-ModuleMember -Function $public.BaseName