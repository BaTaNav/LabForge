function ConvertTo-LFErrorMessage {
    <#
    .SYNOPSIS
        Zet een fout om naar één korte, duidelijke zin (voor de GUI).
    .DESCRIPTION
        Neemt een ErrorRecord, Exception of tekst en geeft één regel terug, zonder stacktrace.
        Bekende verbindingsfouten (WinRM) krijgen een uitleg. Fouten van de pre-checks
        blijven volledig, omdat ze zeggen welke check faalde. Te lange tekst wordt ingekort.
    .PARAMETER InputObject
        ErrorRecord, Exception of tekst.
    .PARAMETER MaxLength
        Maximale lengte van de tekst (standaard 300).
    .EXAMPLE
        try { Get-LFLabSession -HostName LF-HV01 } catch { ConvertTo-LFErrorMessage $_ }
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory, Position = 0, ValueFromPipeline)]
        [AllowNull()]
        [AllowEmptyString()]
        [object]$InputObject,

        [ValidateRange(50, 2000)]
        [int]$MaxLength = 300
    )

    process {
        $message = if ($InputObject -is [System.Management.Automation.ErrorRecord]) {
            $InputObject.Exception.Message
        }
        elseif ($InputObject -is [System.Exception]) {
            $InputObject.Message
        }
        else {
            "$InputObject"
        }

        # Eén regel
        $text = (@("$message" -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) -join ' '
        if (-not $text) { return 'Onbekende fout.' }

        # Bekende fouten (niet bij pre-checks: daar staat al welke check faalde)
        if ($text -notmatch '^Pre-checks') {
            if ($text -match 'Connecting to remote server (\S+).*Access is denied') {
                return "Geen toegang tot host $($Matches[1]). Controleer de credential (Set-LFHostCredential) en of de account beheerder is op de host."
            }
            if ($text -match 'Connecting to remote server (\S+) failed|WinRM cannot complete the operation') {
                $name = if ($Matches[1]) { " $($Matches[1])" } else { '' }
                return "Host$name niet bereikbaar via WinRM. Staat de server aan en is de verbinding (Tailscale) actief?"
            }
        }

        if ($text.Length -gt $MaxLength) { $text = $text.Substring(0, $MaxLength - 3) + '...' }
        $text
    }
}