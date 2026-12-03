function New-LFHyperVStudentNetwork {
    <#
    .SYNOPSIS
        Maakt het geisoleerde netwerk van één student aan op een Hyper-V-host.
    .DESCRIPTION
        Per student: Internal vSwitch 'LF-<sessie>-<student>-net' met Notes-markering,
        een eigen /24 binnen de gedeelde NAT-prefix, een DHCP-scope met een vaste
        reservatie (MAC -> IP) per machine, en port forwarding van de unieke externe
        poorten naar de VM's. Vereist de DHCP-rol op de host.
        WinNAT laat maar één NAT per host toe; alle studenten delen daarom één NAT.
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie (letters, cijfers, koppelteken).
    .PARAMETER StudentId
        Id van de student (letters, cijfers, koppelteken).
    .PARAMETER Template
        Template-object (uit Get-LFTemplate).
    .PARAMETER Ports
        Externe poorten van deze student (uit Get-LFPortAssignment), in volgorde van de templatepoorten.
    .PARAMETER Credential
        Credential voor de host.
    .PARAMETER NetworkBase
        Eerste twee octetten van de NAT-prefix (standaard 172.30 -> 172.30.0.0/16).
    .PARAMETER NatName
        Naam van de gedeelde NAT.
    .PARAMETER DnsServer
        DNS-server(s) die via DHCP aan de VM's worden gegeven.
    .EXAMPLE
        New-LFHyperVStudentNetwork -HostConfig $h -SessionId S1 -StudentId student01 -Template $t -Ports 40000,40001 -Credential $cred
    .LINK
        https://learn.microsoft.com/virtualization/hyper-v-on-windows/user-guide/setup-nat-network
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$StudentId,
        [Parameter(Mandatory)][pscustomobject]$Template,
        [int[]]$Ports = @(),
        [pscredential]$Credential,
        [ValidatePattern('^\d{1,3}\.\d{1,3}$')][string]$NetworkBase = '172.30',
        [ValidateNotNullOrEmpty()][string]$NatName = 'LabForge',
        [string[]]$DnsServer = @('1.1.1.1')
    )

    $switchName = "LF-$SessionId-$StudentId-net"
    $notes = "LabForge;session=$SessionId;student=$StudentId"
    $machines = @($Template.machines)

    # Aantal poorten van de template moet overeenkomen met de toegewezen poorten
    $needed = 0
    foreach ($machine in $machines) {
        if ($machine.PSObject.Properties['ports']) { $needed += @($machine.ports).Count }
    }
    if ($needed -ne $Ports.Count) {
        throw "Aantal poorten klopt niet: template '$($Template.name)' vraagt $needed, opgegeven $($Ports.Count)."
    }

    # Plan: elke machine een vast host-octet (.10, .11, ...), elke templatepoort de volgende externe poort
    $machinePlan = [System.Collections.Generic.List[pscustomobject]]::new()
    $portPlan = [System.Collections.Generic.List[pscustomobject]]::new()
    $octet = 10
    $portIndex = 0
    foreach ($machine in $machines) {
        $machinePlan.Add([pscustomobject]@{ Name = $machine.name; HostOctet = $octet })
        $machinePorts = if ($machine.PSObject.Properties['ports']) { @($machine.ports) } else { @() }
        foreach ($port in $machinePorts) {
            $portPlan.Add([pscustomobject]@{
                ExternalPort = $Ports[$portIndex]
                Machine      = $machine.name
                HostOctet    = $octet
                InternalPort = $port.internalPort
                Protocol     = $port.protocol
            })
            $portIndex++
        }
        $octet++
    }

    $plan = @{
        SwitchName  = $switchName
        Notes       = $notes
        NatName     = $NatName
        NetworkBase = $NetworkBase
        DnsServer   = $DnsServer
        Machines    = $machinePlan.ToArray()
        Ports       = $portPlan.ToArray()
    }

    if (-not $PSCmdlet.ShouldProcess($HostConfig.ComputerName, "Netwerk $switchName aanmaken")) { return }

    Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $ErrorActionPreference = 'Stop'
        $prefix = "$($Plan.NetworkBase).0.0/16"
        $alias = "vEthernet ($($Plan.SwitchName))"

        # Mutex: studenten die parallel worden uitgerold mogen niet hetzelfde subnet kiezen
        $mutex = [System.Threading.Mutex]::new($false, 'Global\LabForgeNetwork')
        try { $acquired = $mutex.WaitOne([TimeSpan]::FromMinutes(2)) }
        catch [System.Threading.AbandonedMutexException] { $acquired = $true }
        if (-not $acquired) { throw 'Timeout: een ander LabForge-netwerk wordt nog aangemaakt.' }

        $subnet = $null
        $switchCreated = $false
        $scopeCreated = $false
        try {
            if (Get-VMSwitch -Name $Plan.SwitchName -ErrorAction SilentlyContinue) {
                throw "Switch '$($Plan.SwitchName)' bestaat al."
            }

            # 1. Eén gedeelde NAT (WinNAT laat er maar één per host toe)
            $nat = @(Get-NetNat -ErrorAction SilentlyContinue)
            if ($nat.Count -eq 0) {
                $null = New-NetNat -Name $Plan.NatName -InternalIPInterfaceAddressPrefix $prefix
            }
            elseif ($nat[0].Name -ne $Plan.NatName -or $nat[0].InternalIPInterfaceAddressPrefix -ne $prefix) {
                throw "Er bestaat al een andere NAT ('$($nat[0].Name)', $($nat[0].InternalIPInterfaceAddressPrefix)). WinNAT laat er maar één toe: verwijder die eerst met Remove-NetNat."
            }

            # 2. Eerste vrije /24 binnen de NAT-prefix
            $used = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                Where-Object { $_.IPAddress -like "$($Plan.NetworkBase).*.1" } |
                ForEach-Object { [int]$_.IPAddress.Split('.')[2] })
            $index = 1..254 | Where-Object { $_ -notin $used } | Select-Object -First 1
            if (-not $index) { throw "Geen vrij subnet meer in $prefix." }
            $subnet = "$($Plan.NetworkBase).$index"
            $gateway = "$subnet.1"
            $scopeId = "$subnet.0"

            # 3. Internal switch met Notes-markering + gateway-IP op de host-vNIC
            $null = New-VMSwitch -Name $Plan.SwitchName -SwitchType Internal -Notes $Plan.Notes
            $switchCreated = $true
            $deadline = (Get-Date).AddSeconds(15)
            while (-not (Get-NetAdapter -Name $alias -ErrorAction SilentlyContinue)) {
                if ((Get-Date) -gt $deadline) { throw "Host-vNIC '$alias' verscheen niet." }
                Start-Sleep -Milliseconds 500
            }
            $null = New-NetIPAddress -InterfaceAlias $alias -IPAddress $gateway -PrefixLength 24

            # Wachten tot het gateway-IP actief is (niet meer 'Tentative'), anders kan DHCP er niet aan binden
            $deadline = (Get-Date).AddSeconds(15)
            while ((Get-NetIPAddress -InterfaceAlias $alias -IPAddress $gateway -ErrorAction SilentlyContinue).AddressState -ne 'Preferred') {
                if ((Get-Date) -gt $deadline) { throw "Gateway-IP $gateway op '$alias' wordt niet actief." }
                Start-Sleep -Milliseconds 500
            }

            # 4. DHCP-scope met vaste reservatie per machine (MAC -> IP)
            Add-DhcpServerv4Scope -Name $Plan.SwitchName -Description $Plan.Notes `
                -StartRange "$subnet.10" -EndRange "$subnet.250" -SubnetMask 255.255.255.0 -State Active
            $scopeCreated = $true
            Set-DhcpServerv4OptionValue -ScopeId $scopeId -Router $gateway
            if ($Plan.DnsServer) { Set-DhcpServerv4OptionValue -ScopeId $scopeId -DnsServer $Plan.DnsServer -Force }
            # DHCP-binding: enkele pogingen, de DHCP-server ziet een nieuwe interface niet altijd meteen
            $attempt = 0
            while ($true) {
                try {
                    Set-DhcpServerv4Binding -InterfaceAlias $alias -BindingState $true
                    break
                }
                catch {
                    $attempt++
                    if ($attempt -ge 5) { throw }
                    Start-Sleep -Seconds 2
                }
            }

            $machineResult = foreach ($m in $Plan.Machines) {
                $ip = "$subnet.$($m.HostOctet)"
                # Vaste MAC binnen de Hyper-V-range (00-15-5D), uniek per subnet en machine
                $mac = '00-15-5D-4C-{0:X2}-{1:X2}' -f [int]$index, [int]$m.HostOctet
                Add-DhcpServerv4Reservation -ScopeId $scopeId -IPAddress $ip -ClientId $mac `
                    -Name "$($Plan.SwitchName)-$($m.Name)" -Description $Plan.Notes
                [pscustomobject]@{ Name = $m.Name; IPAddress = $ip; MacAddress = $mac.Replace('-', '') }
            }

            # 5. Port forwarding: unieke externe poort -> poort van de VM
            $mappingResult = foreach ($p in $Plan.Ports) {
                $ip = "$subnet.$($p.HostOctet)"
                $null = Add-NetNatStaticMapping -NatName $Plan.NatName -Protocol $p.Protocol `
                    -ExternalIPAddress '0.0.0.0' -ExternalPort $p.ExternalPort `
                    -InternalIPAddress $ip -InternalPort $p.InternalPort
                [pscustomobject]@{
                    ExternalPort      = $p.ExternalPort
                    Machine           = $p.Machine
                    InternalIPAddress = $ip
                    InternalPort      = $p.InternalPort
                    Protocol          = $p.Protocol
                }
            }

            [pscustomobject]@{
                SwitchName   = $Plan.SwitchName
                Subnet       = "$scopeId/24"
                Gateway      = $gateway
                Machines     = @($machineResult)
                PortMappings = @($mappingResult)
            }
        }
        catch {
            # Opruimen wat deze aanroep al aangemaakt heeft
            $err = $_
            if ($subnet) {
                Get-NetNatStaticMapping -NatName $Plan.NatName -ErrorAction SilentlyContinue |
                    Where-Object { $_.InternalIPAddress -like "$subnet.*" } |
                    Remove-NetNatStaticMapping -Confirm:$false -ErrorAction SilentlyContinue
            }
            if ($scopeCreated) { Remove-DhcpServerv4Scope -ScopeId "$subnet.0" -Force -ErrorAction SilentlyContinue }
            if ($switchCreated) { Remove-VMSwitch -Name $Plan.SwitchName -Force -ErrorAction SilentlyContinue }
            throw $err
        }
        finally {
            $mutex.ReleaseMutex()
            $mutex.Dispose()
        }
    }
}