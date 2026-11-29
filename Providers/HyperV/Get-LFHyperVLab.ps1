function Get-LFHyperVLab {
    <#
    .SYNOPSIS
        Provider-operatie Get: resources van een sessie opzoeken. STUB - uitgewerkt in Fase 2.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][string]$SessionId,
        [pscredential]$Credential
    )
    throw [System.NotImplementedException]::new('Get-LFHyperVLab: wordt uitgewerkt in Fase 2.')
}