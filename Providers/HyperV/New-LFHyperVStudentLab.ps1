function New-LFHyperVStudentLab {
    <#
    .SYNOPSIS
        Provider-operatie New: maakt het labo van één student aan op een Hyper-V-host.
    .DESCRIPTION
        0. Alle resources als 'Planned' in het studentmanifest (VÓÓR aanmaak).
        1. Netwerk via New-LFHyperVStudentNetwork (switch, DHCP-reservaties, port forwarding).
        2. Per machine uit de template: differencing disk in <SessionRoot>\<sessie>\<student>,
           VM 'LF-<sessie>-<student>-<machine>' met CPU/RAM uit de template, Notes-markering
           en vaste MAC (zodat DHCP het gereserveerde IP geeft).
        3. VM's starten en wachten tot ze draaien en hun IP rapporteren (via hvtools).
        4. Wachtwoord van de student en nieuwe SSH-hostkeys zetten (Initialize-LFHyperVGuest).
        Na elke stap wordt het manifest bijgewerkt (Created). Rollback: faalt stap 1-3, dan
        wordt enkel opgeruimd wat deze aanroep zelf aanmaakte en worden de resources 'Removed'.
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
        Wachtwoord voor de student (komt nooit in het manifest).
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
    $portNumbers = [int[]]@($Ports)

    if (-not $PSCmdlet.ShouldProcess($HostConfig.ComputerName, "Labo voor $studentId aanmaken (sessie $SessionId)")) { return }

    # 0. Alle resources als 'Planned' in het manifest, VÓÓR aanmaak (namen liggen vast)
    $newResource = { param($Type, $Name, $Status, $Id) [pscustomobject]@{ Type = $Type; Name = [string]$Name; Status = $Status; Id = $Id } }
    $switchName = "LF-$SessionId-$studentId-net"
    $studentDir = [System.IO.Path]::Combine($HostConfig.SessionRoot, $SessionId, $studentId)

    $planned = [System.Collections.Generic.List[object]]::new()
    $planned.Add((& $newResource 'VMSwitch' $switchName 'Planned'))
    $planned.Add((& $newResource 'DhcpScope' $switchName 'Planned'))
    foreach ($p in $portNumbers) { $planned.Add((& $newResource 'NatMapping' $p 'Planned')) }
    foreach ($machine in @($Template.machines)) {
        $planned.Add((& $newResource 'VM' "LF-$SessionId-$studentId-$($machine.name)" 'Planned'))
        $planned.Add((& $newResource 'VHD' (Join-Path $studentDir "$($machine.name).vhdx") 'Planned'))
    }

    $manifestArgs = @{ HostConfig = $HostConfig; SessionId = $SessionId; StudentId = $studentId; Credential = $Credential }
    Set-LFStudentManifest @manifestArgs -Status Deploying -Resources $planned -RequireNew

    $networkCreated = $false
    try {
        # 1. Netwerk (switch, DHCP-reservaties, port forwarding)
        $network = New-LFHyperVStudentNetwork -HostConfig $HostConfig -SessionId $SessionId -StudentId $studentId `
            -Template $Template -Ports $portNumbers -Credential $Credential
        $networkCreated = $true

        $netResources = @(
            (& $newResource 'VMSwitch' $network.SwitchName 'Created')
            (& $newResource 'DhcpScope' $network.SwitchName 'Created' $network.Subnet)
        )
        $netResources += @($network.PortMappings | ForEach-Object {
                & $newResource 'NatMapping' $_.ExternalPort 'Created' "$($_.InternalIPAddress):$($_.InternalPort)"
            })
        Set-LFStudentManifest @manifestArgs -Resources $netResources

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

        # 3. VM's aanmaken, starten en wachten (met eigen rollback op de host)
        $created = Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
            param($Plan)
            $ErrorActionPreference = 'Stop'

            $studentDir = Join-Path $Plan.SessionRoot (Join-Path $Plan.SessionId $Plan.StudentId)
            $dirCreated = -not (Test-Path -Path $studentDir)
            $createdVmIds = [System.Collections.Generic.List[string]]::new()
            $createdDisks = [System.Collections.Generic.List[string]]::new()

            try {
                New-Item -ItemType Directory -Path $studentDir -Force | Out-Null

                $vms = foreach ($m in $Plan.Machines) {
                    # Hyper-V laat dubbele VM-namen toe: zelf controleren
                    if (Get-VM -Name $m.VMName -ErrorAction SilentlyContinue) {
                        throw "VM '$($m.VMName)' bestaat al."
                    }

                    $parent = Join-Path $Plan.ImageRoot $m.Image
                    if (-not (Test-Path -Path $parent -PathType Leaf)) {
                        throw "Basis-image '$parent' niet gevonden."
                    }

                    $vhd = Join-Path $studentDir "$($m.Name).vhdx"
                    $null = New-VHD -Path $vhd -ParentPath $parent -Differencing
                    $createdDisks.Add($vhd)

                    $vm = New-VM -Name $m.VMName -Generation 2 -MemoryStartupBytes ([int64]$m.MemoryMB * 1MB) `
                        -VHDPath $vhd -SwitchName $Plan.SwitchName
                    $createdVmIds.Add($vm.VMId.ToString())

                    Set-VM -VM $vm -ProcessorCount $m.Cpu -StaticMemory -AutomaticCheckpointsEnabled $false -Notes $Plan.Notes
                    Set-VMFirmware -VM $vm -EnableSecureBoot Off
                    Get-VMNetworkAdapter -VM $vm | Set-VMNetworkAdapter -StaticMacAddress $m.MacAddress
                    Start-VM -VM $vm

                    [pscustomobject]@{ Name = $m.Name; VMName = $vm.Name; VMId = $vm.VMId.ToString(); IPAddress = $m.IPAddress; Disk = $vhd }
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
                        Disk      = $c.Disk
                        State     = $vm.State.ToString()
                        IPReady   = $ips -contains $c.IPAddress
                    }
                }
            }
            catch {
                # Rollback op de host: enkel wat deze aanroep aanmaakte (op VMId, niet op naam)
                $err = $_
                foreach ($id in $createdVmIds) {
                    $vm = Get-VM -Id $id -ErrorAction SilentlyContinue
                    if ($vm) {
                        Stop-VM -VM $vm -TurnOff -Force -ErrorAction SilentlyContinue
                        Remove-VM -VM $vm -Force -ErrorAction SilentlyContinue
                    }
                }
                foreach ($disk in $createdDisks) { Remove-Item -Path $disk -Force -ErrorAction SilentlyContinue }
                if ($dirCreated) { Remove-Item -Path $studentDir -Recurse -Force -ErrorAction SilentlyContinue }
                throw $err
            }
        }
        $created = @($created | Select-Object Name, VMName, VMId, IPAddress, Disk, State, IPReady)

        $vmResources = foreach ($c in $created) {
            & $newResource 'VM' $c.VMName 'Created' $c.VMId
            & $newResource 'VHD' $c.Disk 'Created'
        }
        Set-LFStudentManifest @manifestArgs -Resources @($vmResources)
    }
    catch {
        # Rollback op de client: netwerk enkel verwijderen als deze aanroep het aanmaakte
        $err = $_
        $rollback = 'opgeruimd'
        $networkRemoved = $true
        if ($networkCreated) {
            try {
                $null = Remove-LFHyperVStudentNetwork -HostConfig $HostConfig -SessionId $SessionId -StudentId $studentId `
                    -Credential $Credential -Confirm:$false
            }
            catch {
                $networkRemoved = $false
                $rollback = "rollback netwerk mislukt: $($_.Exception.Message)"
            }
        }

        # Manifest: alles Removed, behalve het netwerk als dat niet verwijderd kon worden
        $final = foreach ($r in $planned) {
            $isNetwork = $r.Type -in @('VMSwitch', 'DhcpScope', 'NatMapping')
            $status = if ($isNetwork -and -not $networkRemoved) { 'Created' } else { 'Removed' }
            & $newResource $r.Type $r.Name $status
        }
        try { Set-LFStudentManifest @manifestArgs -Status RolledBack -Resources @($final) }
        catch { $rollback += "; manifest niet bijgewerkt: $($_.Exception.Message)" }

        throw "Uitrol van $studentId mislukt ($rollback): $($err.Exception.Message)"
    }

    # 4. Wachtwoord en SSH-hostkeys, enkel voor VM's met een IP (fout = Warning, geen rollback)
    $guest = @()
    $withIp = @($created | Where-Object IPReady | ForEach-Object {
        $name = $_.Name
        $templateMachine = @($Template.machines) | Where-Object name -eq $name | Select-Object -First 1
        $loginUser = if ($templateMachine -and $templateMachine.PSObject.Properties['loginUser']) { $templateMachine.loginUser } else { 'root' }
        [pscustomobject]@{ Name = $name; IPAddress = $_.IPAddress; LoginUser = $loginUser }
    })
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

    $status = if (@($machines | Where-Object { -not $_.GuestReady }).Count -eq 0) { 'OK' } else { 'Warning' }
    $reason = (@($machines | Where-Object { -not $_.GuestReady } | ForEach-Object { "$($_.Name): $($_.GuestError)" }) -join '; ')

    # 5. Eindstatus in het manifest (lukt dit niet, dan werkt het labo toch: enkel in de reden vermelden)
    try {
        Set-LFStudentManifest @manifestArgs -Status $(if ($status -eq 'OK') { 'Deployed' } else { 'DeployedWithWarnings' })
    }
    catch {
        $status = 'Warning'
        $reason = (@($reason, "manifest niet bijgewerkt: $($_.Exception.Message)") | Where-Object { $_ }) -join '; '
    }

    [pscustomobject]@{
        SessionId    = $SessionId
        StudentId    = $studentId
        SwitchName   = $network.SwitchName
        Machines     = $machines
        PortMappings = $network.PortMappings
        Status       = $status
        Reason       = $reason
    }
}