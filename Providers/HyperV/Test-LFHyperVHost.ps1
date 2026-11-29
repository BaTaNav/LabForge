function Test-LFHyperVHost {
    <#
    .SYNOPSIS
        Provider-operatie Test: pre-checks op een Hyper-V-host. STUB - uitgewerkt in Fase 2.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][pscustomobject]$Template,
        [Parameter(Mandatory)][int]$StudentCount,
        [pscredential]$Credential
    )
    throw [System.NotImplementedException]::new('Test-LFHyperVHost: wordt uitgewerkt in Fase 2.')
}