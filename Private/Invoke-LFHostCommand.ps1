function Invoke-LFHostCommand {
    <#
    .SYNOPSIS
        Voert een scriptblock uit op een host: lokaal voor localhost, anders via remoting.
    .PARAMETER HostConfig
        Hostobject uit de config (ComputerName).
    .PARAMETER ScriptBlock
        Code die op de host moet draaien.
    .PARAMETER ArgumentList
        Argumenten voor het scriptblock.
    .PARAMETER Credential
        Credential voor de host (niet nodig voor localhost).
    .EXAMPLE
        Invoke-LFHostCommand -HostConfig $h -Credential $cred -ScriptBlock { hostname }
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [object[]]$ArgumentList = @(),
        [pscredential]$Credential
    )

    $invokeArgs = @{
        ScriptBlock  = $ScriptBlock
        ArgumentList = $ArgumentList
        ErrorAction  = 'Stop'
    }
    if ($HostConfig.ComputerName -notin @('localhost', '.', $env:COMPUTERNAME)) {
        $invokeArgs.ComputerName = $HostConfig.ComputerName
        if ($Credential) { $invokeArgs.Credential = $Credential }
    }

    Invoke-Command @invokeArgs
}