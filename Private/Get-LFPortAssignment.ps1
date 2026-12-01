function Get-LFPortAssignment {
    <#
    .SYNOPSIS
        Wijst elke student unieke poorten toe binnen een poortbereik.
    .DESCRIPTION
        Deelt de poorten in volgorde uit. Poorten in -ExcludePort (bv. al in gebruik
        op de host) worden overgeslagen. Er volgt een fout als het bereik te klein is
        of als een student-id dubbel voorkomt.
    .PARAMETER StudentId
        Lijst met student-id's (uit Import-LFClassList).
    .PARAMETER RangeStart
        Eerste poort van het bereik (uit de config).
    .PARAMETER RangeEnd
        Laatste poort van het bereik (uit de config).
    .PARAMETER PortsPerStudent
        Aantal poorten per student (standaard 1).
    .PARAMETER ExcludePort
        Poorten die niet mogen worden uitgedeeld.
    .EXAMPLE
        Get-LFPortAssignment -StudentId 'student01','student02' -RangeStart 50000 -RangeEnd 50100
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$StudentId,

        [Parameter(Mandatory)]
        [ValidateRange(1024, 65535)]
        [int]$RangeStart,

        [Parameter(Mandatory)]
        [ValidateRange(1024, 65535)]
        [int]$RangeEnd,

        [ValidateRange(1, 100)]
        [int]$PortsPerStudent = 1,

        [int[]]$ExcludePort = @()
    )

    if ($RangeEnd -lt $RangeStart) {
        throw "Ongeldig poortbereik: einde ($RangeEnd) ligt voor begin ($RangeStart)."
    }

    # Group-Object is hoofdletterongevoelig, net als VM-namen in Hyper-V
    $dupes = $StudentId | Group-Object | Where-Object Count -gt 1
    if ($dupes) {
        throw "Dubbele student-id's: $($dupes.Name -join ', ')"
    }

    $excluded = [System.Collections.Generic.HashSet[int]]::new()
    foreach ($p in $ExcludePort) { [void]$excluded.Add($p) }

    $free = @(for ($p = $RangeStart; $p -le $RangeEnd; $p++) {
        if (-not $excluded.Contains($p)) { $p }
    })

    $needed = $StudentId.Count * $PortsPerStudent
    if ($free.Count -lt $needed) {
        throw "Poortbereik $RangeStart-$RangeEnd te klein: $needed poorten nodig, $($free.Count) vrij."
    }

    Write-Verbose "Wijs $needed poorten toe aan $($StudentId.Count) studenten."

    $i = 0
    foreach ($id in $StudentId) {
        [pscustomobject]@{
            StudentId = $id
            Ports     = [int[]]$free[$i..($i + $PortsPerStudent - 1)]
        }
        $i += $PortsPerStudent
    }
}