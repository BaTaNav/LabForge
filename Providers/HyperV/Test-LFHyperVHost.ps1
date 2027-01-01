function Test-LFHyperVHost {
    <#
    .SYNOPSIS
        Provider-operatie Test: pre-checks op een Hyper-V-host.
    .DESCRIPTION
        Verzamelt in één remote call de gegevens van de host en controleert:
        bereikbaarheid, PowerShell 7-endpoint, Hyper-V-service en -rechten,
        basis-images, geheugen, CPU, schijfruimte en vrije poorten.
        Gooit geen exception bij een fout, maar geeft altijd een resultaatobject
        terug (bruikbaar in de GUI). Passed = $true als geen enkele check 'Error' is.
    .PARAMETER HostConfig
        Hostobject uit de config (Name, ComputerName, ImageRoot, SessionRoot).
    .PARAMETER Template
        Template-object (uit Get-LFTemplate).
    .PARAMETER StudentCount
        Aantal studenten waarvoor de host moet volstaan.
    .PARAMETER Credential
        Credential voor de host (niet nodig voor localhost).
    .PARAMETER Ports
        Poorten die gecontroleerd moeten worden (uit Get-LFPortAssignment).
    .PARAMETER DiskPerVMGB
        Geschatte schijfruimte per VM (differencing disk) in GB.
    .PARAMETER MaxVcpuRatio
        Vanaf hoeveel vCPU's per logische processor een warning volgt.
    .PARAMETER MemoryOverheadMB
        Extra geheugen dat Hyper-V per VM gebruikt bovenop memoryMB (schaaltest: tot ±40 MB).
    .PARAMETER MemoryReserveMB
        Geheugen dat vrij moet blijven voor de host zelf.
    .EXAMPLE
        Test-LFHyperVHost -HostConfig $h -Template $t -StudentCount 10 -Credential $cred
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][pscustomobject]$Template,
        [Parameter(Mandatory)][ValidateRange(1, 1000)][int]$StudentCount,
        [pscredential]$Credential,
        [int[]]$Ports = @(),
        [ValidateRange(1, 1000)][int]$DiskPerVMGB = 2,
        [ValidateRange(1, 32)][int]$MaxVcpuRatio = 4,
        [ValidateRange(0, 4096)][int]$MemoryOverheadMB = 64,
        [ValidateRange(0, 65536)][int]$MemoryReserveMB = 1024
    )

    $checks = [System.Collections.Generic.List[pscustomobject]]::new()
    $addCheck = {
        param($Name, $Status, $Message)
        $checks.Add([pscustomobject]@{ Name = $Name; Status = $Status; Message = $Message })
    }
    $usedPorts = @()

    # Draait op de host (ook compatibel met PowerShell 5.1)
    $collect = {
        param([string]$ImageRoot, [string]$SessionRoot, [string[]]$Images)

        $facts = [ordered]@{
            PSVersion         = $PSVersionTable.PSVersion.ToString()
            VmmsStatus        = $null
            HyperVAccess      = $false
            HyperVError       = $null
            LogicalProcessors = [Environment]::ProcessorCount
            FreeMemoryMB      = $null
            SessionRootFreeGB = $null
            MissingImages     = @()
            UsedPorts         = @()
        }

        $svc = Get-Service -Name vmms -ErrorAction SilentlyContinue
        if ($svc) { $facts.VmmsStatus = $svc.Status.ToString() }

        try { $null = Get-VMHost -ErrorAction Stop; $facts.HyperVAccess = $true }
        catch { $facts.HyperVError = $_.Exception.Message }

        $os = Get-CimInstance -ClassName Win32_OperatingSystem
        $facts.FreeMemoryMB = [math]::Floor($os.FreePhysicalMemory / 1KB)   # KB -> MB

        try {
            $drive = [System.IO.DriveInfo]::new([System.IO.Path]::GetPathRoot($SessionRoot))
            $facts.SessionRootFreeGB = [math]::Round($drive.AvailableFreeSpace / 1GB, 1)
        }
        catch { $facts.SessionRootFreeGB = $null }

        $facts.MissingImages = @($Images | Where-Object { -not (Test-Path (Join-Path $ImageRoot $_) -PathType Leaf) })

        $used = @()
        $used += @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue).LocalPort
        $used += @(Get-NetNatStaticMapping -ErrorAction SilentlyContinue).ExternalPort
        $facts.UsedPorts = @($used | Where-Object { $_ } | Sort-Object -Unique)

        [pscustomobject]$facts
    }

    $images = @($Template.machines.image | Sort-Object -Unique)
    $isLocal = $HostConfig.ComputerName -in @('localhost', '.', $env:COMPUTERNAME)

    $invokeArgs = @{
        ScriptBlock  = $collect
        ArgumentList = $HostConfig.ImageRoot, $HostConfig.SessionRoot, $images
        ErrorAction  = 'Stop'
    }
    if (-not $isLocal) {
        $invokeArgs.ComputerName = $HostConfig.ComputerName
        if ($Credential) { $invokeArgs.Credential = $Credential }
    }

    # Eerst via het PowerShell 7-endpoint (nodig voor -Parallel), anders via het standaard endpoint
    $facts = $null
    $hasPs7 = $false
    $connectError = $null
    if ($isLocal) {
        try {
            $facts = Invoke-Command @invokeArgs
            $hasPs7 = $PSVersionTable.PSVersion.Major -ge 7
        }
        catch { $connectError = $_.Exception.Message }
    }
    else {
        try {
            $facts = Invoke-Command @invokeArgs -ConfigurationName 'PowerShell.7'
            $hasPs7 = $true
        }
        catch {
            Write-Verbose "PowerShell.7-endpoint niet bruikbaar op $($HostConfig.ComputerName): $($_.Exception.Message)"
            try { $facts = Invoke-Command @invokeArgs }
            catch { $connectError = $_.Exception.Message }
        }
    }

    if (-not $facts) {
        & $addCheck 'Bereikbaar' 'Error' "Host '$($HostConfig.ComputerName)' niet bereikbaar via remoting: $connectError"
    }
    else {
        & $addCheck 'Bereikbaar' 'OK' "Verbonden met $($HostConfig.ComputerName) (PowerShell $($facts.PSVersion))."

        # PowerShell 7-endpoint
        if ($hasPs7) {
            & $addCheck 'PowerShell7' 'OK' 'PowerShell 7-endpoint beschikbaar (nodig voor parallelle uitrol).'
        }
        else {
            & $addCheck 'PowerShell7' 'Error' "Geen PowerShell 7-endpoint. Installeer PowerShell 7 op de host en voer daar in pwsh (via RDP) 'Enable-PSRemoting -Force' uit."
        }

        # Hyper-V-service
        if ($facts.VmmsStatus -eq 'Running') {
            & $addCheck 'HyperVService' 'OK' 'Hyper-V-service (vmms) draait.'
        }
        elseif ($facts.VmmsStatus) {
            & $addCheck 'HyperVService' 'Error' "Hyper-V-service (vmms) staat op '$($facts.VmmsStatus)'."
        }
        else {
            & $addCheck 'HyperVService' 'Error' 'Hyper-V-service (vmms) niet gevonden. Is de Hyper-V-rol geinstalleerd?'
        }

        # Hyper-V-rechten
        if ($facts.HyperVAccess) {
            & $addCheck 'HyperVRechten' 'OK' 'Hyper-V-cmdlets bruikbaar met deze account.'
        }
        else {
            & $addCheck 'HyperVRechten' 'Error' "Geen toegang tot Hyper-V: $($facts.HyperVError) (account moet admin of lid van 'Hyper-V Administrators' zijn)."
        }

        # Basis-images
        $missing = @($facts.MissingImages | Where-Object { $_ })
        if ($missing.Count -eq 0) {
            & $addCheck 'Images' 'OK' "Alle basis-images gevonden in $($HostConfig.ImageRoot)."
        }
        else {
            & $addCheck 'Images' 'Error' "Ontbrekende basis-images in $($HostConfig.ImageRoot): $($missing -join ', ')"
        }

        # Geheugen: memoryMB + overhead per VM, plus een reserve voor de host
        $vmCount = @($Template.machines).Count
        $memPerStudent = ($Template.machines | Measure-Object -Property memoryMB -Sum).Sum + ($vmCount * $MemoryOverheadMB)
        $memNeeded = ($memPerStudent * $StudentCount) + $MemoryReserveMB
        $memDetail = "$StudentCount x $memPerStudent MB (incl. $MemoryOverheadMB MB overhead per VM) + $MemoryReserveMB MB reserve host"
        if ($facts.FreeMemoryMB -ge $memNeeded) {
            & $addCheck 'Geheugen' 'OK' "Geheugen: $memNeeded MB nodig ($memDetail), $($facts.FreeMemoryMB) MB vrij."
        }
        else {
            & $addCheck 'Geheugen' 'Error' "Te weinig geheugen: $memNeeded MB nodig ($memDetail), $($facts.FreeMemoryMB) MB vrij."
        }

        # CPU (overcommit is normaal bij Hyper-V, daarom enkel een warning)
        $maxCpu = ($Template.machines | Measure-Object -Property cpu -Maximum).Maximum
        $vcpuNeeded = ($Template.machines | Measure-Object -Property cpu -Sum).Sum * $StudentCount
        $lp = $facts.LogicalProcessors
        if ($maxCpu -gt $lp) {
            & $addCheck 'CPU' 'Error' "Een machine vraagt $maxCpu vCPU's, de host heeft maar $lp logische processors."
        }
        elseif ($vcpuNeeded -gt ($lp * $MaxVcpuRatio)) {
            & $addCheck 'CPU' 'Warning' "$vcpuNeeded vCPU's nodig op $lp logische processors (meer dan ${MaxVcpuRatio}:1); labo's kunnen traag zijn."
        }
        else {
            & $addCheck 'CPU' 'OK' "CPU: $vcpuNeeded vCPU's op $lp logische processors."
        }

        # Schijfruimte
        $diskNeeded = $StudentCount * @($Template.machines).Count * $DiskPerVMGB
        if ($null -eq $facts.SessionRootFreeGB) {
            & $addCheck 'Schijf' 'Error' "Vrije schijfruimte voor $($HostConfig.SessionRoot) kon niet bepaald worden."
        }
        elseif ($facts.SessionRootFreeGB -ge $diskNeeded) {
            & $addCheck 'Schijf' 'OK' "Schijf: ~$diskNeeded GB nodig, $($facts.SessionRootFreeGB) GB vrij."
        }
        else {
            & $addCheck 'Schijf' 'Error' "Te weinig schijfruimte op $($HostConfig.SessionRoot): ~$diskNeeded GB nodig, $($facts.SessionRootFreeGB) GB vrij."
        }

        # Poorten
        $usedPorts = [int[]]@($facts.UsedPorts | Where-Object { $_ })
        if ($Ports.Count -eq 0) {
            & $addCheck 'Poorten' 'OK' "Geen poorten opgegeven; $($usedPorts.Count) poorten in gebruik op de host."
        }
        else {
            $conflicts = @($Ports | Where-Object { $_ -in $usedPorts })
            if ($conflicts.Count -eq 0) {
                & $addCheck 'Poorten' 'OK' "$($Ports.Count) poorten gecontroleerd, allemaal vrij."
            }
            else {
                & $addCheck 'Poorten' 'Error' "Poorten al in gebruik op de host: $($conflicts -join ', ')"
            }
        }
    }

    [pscustomobject]@{
        HostName     = $HostConfig.Name
        ComputerName = $HostConfig.ComputerName
        Passed       = -not ($checks.Status -contains 'Error')
        Checks       = $checks.ToArray()
        UsedPorts    = $usedPorts
    }
}