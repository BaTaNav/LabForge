function New-LFHyperVStudentLab {
    <#
    .SYNOPSIS
        Provider-operatie New: labo van één student aanmaken. STUB - uitgewerkt in Fase 2.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][string]$SessionId,
        [Parameter(Mandatory)][pscustomobject]$Student,
        [Parameter(Mandatory)][pscustomobject]$Template,
        [Parameter(Mandatory)][object[]]$Ports,
        [Parameter(Mandatory)][securestring]$Password,
        [pscredential]$Credential
    )
    throw [System.NotImplementedException]::new('New-LFHyperVStudentLab: wordt uitgewerkt in Fase 2.')
}