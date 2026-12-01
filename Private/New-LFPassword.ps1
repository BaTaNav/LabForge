function New-LFPassword {
    <#
    .SYNOPSIS
        Genereert een cryptografisch willekeurig wachtwoord.
    .DESCRIPTION
        Gebruikt RandomNumberGenerator (CSPRNG) in plaats van Get-Random, omdat
        Get-Random niet cryptografisch veilig is. Het wachtwoord bevat altijd minstens
        1 hoofdletter, kleine letter, cijfer en symbool (Windows-complexiteitsregels).
        Verwarrende tekens (0/O, 1/l/I) en tekens die CSV/HTML/XML kunnen breken
        (" ' , < > & $) worden niet gebruikt, omdat het wachtwoord op een toegangsfiche komt.
    .PARAMETER Length
        Lengte van het wachtwoord (12-128, standaard 16; neem de waarde uit de config).
    .EXAMPLE
        New-LFPassword -Length 16
    .LINK
        https://learn.microsoft.com/dotnet/api/system.security.cryptography.randomnumbergenerator.getint32
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [ValidateRange(12, 128)]
        [int]$Length = 16
    )

    $sets = @(
        'ABCDEFGHJKLMNPQRSTUVWXYZ'
        'abcdefghijkmnopqrstuvwxyz'
        '23456789'
        '!@#%*-_+?'
    )
    $all = -join $sets
    $rng = [System.Security.Cryptography.RandomNumberGenerator]

    $chars = [System.Collections.Generic.List[char]]::new()

    # Eerst 1 teken uit elke klasse, de rest willekeurig uit alle klassen
    foreach ($set in $sets) { $chars.Add($set[$rng::GetInt32($set.Length)]) }
    while ($chars.Count -lt $Length) { $chars.Add($all[$rng::GetInt32($all.Length)]) }

    # Fisher-Yates shuffle, zodat de verplichte tekens niet altijd vooraan staan
    for ($i = $chars.Count - 1; $i -gt 0; $i--) {
        $j = $rng::GetInt32($i + 1)
        $tmp = $chars[$i]; $chars[$i] = $chars[$j]; $chars[$j] = $tmp
    }

    -join $chars
}