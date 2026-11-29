function Remove-LFHyperVLab {
    <#
    .SYNOPSIS
        Provider-operatie Remove: resources van een sessie verwijderen. STUB - uitgewerkt in Fase 2/3.
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][string]$SessionId,
        [pscredential]$Credential
    )
    throw [System.NotImplementedException]::new('Remove-LFHyperVLab: wordt uitgewerkt in Fase 2/3.')
}