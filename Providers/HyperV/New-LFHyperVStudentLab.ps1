function New-LFHyperVStudentLab {
    <#
    .SYNOPSIS
        Provider-operatie New: maakt het labo van één student aan op een Hyper-V-host.
    .DESCRIPTION
        1. Netwerk via New-LFHyperVStudentNetwork (switch, DHCP-reservaties, port forwarding).
        2. Per machine uit de template: differencing disk in <SessionRoot>\<sessie>\<student>,
           VM 'LF-<sessie>-<student>-<machine>' met CPU/RAM uit de template, Notes-markering
           en vaste MAC (zodat DHCP het gereserveerde IP geeft).
        3. VM's starten en wachten tot ze draaien en hun IP rapporteren (via hvtools).
        4. Wachtwoord van de student en nieuwe SSH-hostkeys zetten (Initialize-LFHyperVGuest).
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER SessionId
        Id van de sessie.
    .PARAMETER Student
        Studentobject (uit Import-LFClassList), met minstens StudentId.
    .PARAMETER Template
        Template-object (uit Get-LFTemplate).
    .PARAMETER Ports
        Externe poorten van deze student (uit Get-LFPortAssignment).
    .PARAMETER Password
        Wachtwoord voor de student.
    .PARAMETER Credential
        Credential voor de host.
    .PARAMETER TimeoutSeconds
        Hoe lang gewacht wordt tot de VM's draaien en hun IP hebben.
    .EXAMPLE
        New-LFHyperVStudentLab -HostConfig $h -SessionId S1 -Student $s -Template $t -Ports 40000 -Password $pw -Credential $cred
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9-]+$')][string]$SessionId,
        [Parameter(Mandatory)][pscustomobject]$Student,
        [Parameter(Mandatory)][pscustomobject]$Template,
        [Parameter(Mandatory)][object[]]$Ports,
        [Parameter(Mandatory)][securestring]$Password,
        [pscredential]$Credential,
        [ValidateRange(10, 600)][int]$TimeoutSeconds = 120
    )

    if (-not $Student.PSObject.Properties['StudentId']) {
        throw 'Studentobject heeft geen StudentId.'
    }
    $studentId = $Student.StudentId
    $notes = "LabForge;session=$SessionId;student=$studentId"

    if (-not $PSCmdlet.ShouldProcess($HostConfig.ComputerName, "Labo voor $studentId aanmaken (sessie $SessionId)")) { return }

    # 1. Netwerk (switch, DHCP-reservaties, port forwarding)
    $network = New-LFHyperVStudentNetwork -HostConfig $HostConfig -SessionId $SessionId -StudentId $studentId `
        -Template $Template -Ports ([int[]]@($Ports)) -Credential $Credential

    # 2. Plan per machine: template (CPU/RAM/image) + netwerk (IP/MAC)
    $machinePlan = foreach ($machine in @($Template.machines)) {
        $netMachine = $network.Machines | Where-Object Name -eq $machine.name
        if (-not $netMachine) { throw "Geen netwerkgegevens voor machine '$($machine.name)'." }
        [pscustomobject]@{
            Name       = $machine.name
            VMName     = "LF-$SessionId-$studentId-$($machine.name)"
            Cpu        = $machine.cpu
            MemoryMB   = $machine.memoryMB
            Image      = $machine.image
            IPAddress  = $netMachine.IPAddress
            MacAddress = $netMachine.MacAddress
        }
    }

    $plan = @{
        SessionId      = $SessionId
        StudentId      = $studentId
        Notes          = $notes
        SwitchName     = $network.SwitchName
        ImageRoot      = $HostConfig.ImageRoot
        SessionRoot    = $HostConfig.SessionRoot
        TimeoutSeconds = $TimeoutSeconds
        Machines       = @($machinePlan)
    }

    # 3. VM's aanmaken, starten en wachten
    $created = Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $ErrorActionPreference = 'Stop'

        $studentDir = Join-Path $Plan.SessionRoot (Join-Path $Plan.SessionId $Plan.StudentId)
        New-Item -ItemType Directory -Path $studentDir -Force | Out-Null

        $vms = foreach ($m in $Plan.Machines) {
            # Hyper-V laat dubbele VM-namen toe: zelf controleren
            if (Get-VM -Name $m.VMName -ErrorAction SilentlyContinue) {
                throw "VM '$($m.VMName)' bestaat al."
            }

            $vhd = Join-Path $studentDir "$($m.Name).vhdx"
            $null = New-VHD -Path $vhd -ParentPath (Join-Path $Plan.ImageRoot $m.Image) -Differencing

            $vm = New-VM -Name $m.VMName -Generation 2 -MemoryStartupBytes ([int64]$m.MemoryMB * 1MB) `
                -VHDPath $vhd -SwitchName $Plan.SwitchName
            Set-VM -VM $vm -ProcessorCount $m.Cpu -StaticMemory -AutomaticCheckpointsEnabled $false -Notes $Plan.Notes
            Set-VMFirmware -VM $vm -EnableSecureBoot Off
            Get-VMNetworkAdapter -VM $vm | Set-VMNetworkAdapter -StaticMacAddress $m.MacAddress
            Start-VM -VM $vm

            [pscustomobject]@{ Name = $m.Name; VMName = $vm.Name; VMId = $vm.VMId.ToString(); IPAddress = $m.IPAddress }
        }

        # Wachten tot elke VM draait en het verwachte IP rapporteert (hvtools/KVP)
        $deadline = (Get-Date).AddSeconds($Plan.TimeoutSeconds)
        foreach ($c in $vms) {
            do {
                $vm = Get-VM -Id $c.VMId
                $ips = @((Get-VMNetworkAdapter -VM $vm).IPAddresses)
                $ready = $vm.State -eq 'Running' -and $ips -contains $c.IPAddress
                if (-not $ready) { Start-Sleep -Seconds 3 }
            } until ($ready -or (Get-Date) -gt $deadline)

            [pscustomobject]@{
                Name      = $c.Name
                VMName    = $c.VMName
                VMId      = $c.VMId
                IPAddress = $c.IPAddress
                State     = $vm.State.ToString()
                IPReady   = $ips -contains $c.IPAddress
            }
        }
    }
    $created = @($created | Select-Object Name, VMName, VMId, IPAddress, State, IPReady)

    # 4. Wachtwoord en SSH-hostkeys, enkel voor VM's met een IP
    $guest = @()
    $withIp = @($created | Where-Object IPReady)
    if ($withIp.Count -gt 0) {
        $guest = @(Initialize-LFHyperVGuest -HostConfig $HostConfig -Machines $withIp -Password $Password -Credential $Credential)
    }

    $machines = foreach ($m in $created) {
        $g = $guest | Where-Object Name -eq $m.Name
        [pscustomobject]@{
            Name       = $m.Name
            VMName     = $m.VMName
            VMId       = $m.VMId
            IPAddress  = $m.IPAddress
            State      = $m.State
            IPReady    = $m.IPReady
            GuestReady = [bool]($g -and $g.Success)
            GuestError = if ($g) { $g.Error } else { 'VM rapporteerde geen IP' }
        }
    }
    $machines = @($machines)

    [pscustomobject]@{
        SessionId    = $SessionId
        StudentId    = $studentId
        SwitchName   = $network.SwitchName
        Machines     = $machines
        PortMappings = $network.PortMappings
        Status       = if (@($machines | Where-Object { -not $_.GuestReady }).Count -eq 0) { 'OK' } else { 'Warning' }
        Reason       = (@($machines | Where-Object { -not $_.GuestReady } | ForEach-Object { "$($_.Name): $($_.GuestError)" }) -join '; ')
    }
}