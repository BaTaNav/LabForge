function Remove-LFHyperVStudentNetwork {
    <#
    .SYNOPSIS
        Verwijdert het netwerk van één student (port forwarding, DHCP-scope, switch).
    .DESCRIPTION
        Verwijdert enkel als de Notes van de switch exact overeenkomen met
        'LabForge;session=<id>;student=<id>'. De gedeelde NAT blijft bestaan.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER StudentId
        Id van de student.
    .PARAMETER Credential
        Credential voor de host.
    .PARAMETER NatName
        Naam van de gedeelde NAT.
    .EXAMPLE
        Remove-LFHyperVStudentNetwork -HostConfig $h -SessionId S1 -StudentId student01 -Credential $cred -Confirm:$false
    #>
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$StudentId,
        [pscredential]$Credential,
        [ValidateNotNullOrEmpty()][string]$NatName = 'LabForge'
    )

    $plan = @{
        SwitchName = "LF-$SessionId-$StudentId-net"
        Notes      = "LabForge;session=$SessionId;student=$StudentId"
        NatName    = $NatName
    }

    if (-not $PSCmdlet.ShouldProcess($HostConfig.ComputerName, "Netwerk $($plan.SwitchName) verwijderen")) { return }

    Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $ErrorActionPreference = 'Stop'

        $switches = @(Get-VMSwitch -Name $Plan.SwitchName -ErrorAction SilentlyContinue)
        if ($switches.Count -eq 0) {
            return [pscustomobject]@{ SwitchName = $Plan.SwitchName; Removed = $false; RemovedMappings = 0; Reason = 'Switch niet gevonden' }
        }
        if ($switches.Count -gt 1) {
            throw "Meerdere switches met naam '$($Plan.SwitchName)'; niets verwijderd."
        }
        if ($switches[0].Notes -ne $Plan.Notes) {
            throw "Switch '$($Plan.SwitchName)' heeft niet de verwachte LabForge-markering; niet verwijderd."
        }

        $removedMappings = 0
        $alias = "vEthernet ($($Plan.SwitchName))"
        $gateway = Get-NetIPAddress -InterfaceAlias $alias -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Select-Object -First 1
        if ($gateway) {
            $subnet = $gateway.IPAddress -replace '\.1$', ''
            $maps = @(Get-NetNatStaticMapping -NatName $Plan.NatName -ErrorAction SilentlyContinue |
                Where-Object { $_.InternalIPAddress -like "$subnet.*" })
            $maps | Remove-NetNatStaticMapping -Confirm:$false
            $removedMappings = $maps.Count
            Remove-DhcpServerv4Scope -ScopeId "$subnet.0" -Force -ErrorAction SilentlyContinue
        }

        Remove-VMSwitch -Name $Plan.SwitchName -Force
        [pscustomobject]@{ SwitchName = $Plan.SwitchName; Removed = $true; RemovedMappings = $removedMappings; Reason = $null }
    }
}