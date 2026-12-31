#Requires -Version 7.5
<#
.SYNOPSIS
    Schaaltest: rolt sessies van oplopende grootte uit en meet tijd, RAM en schijf per student.
.DESCRIPTION
    Hulpscript voor de documentatie (docs/schaaltest.md), geen onderdeel van de module.
    Per aantal studenten:
    1. Pre-checks met Test-LFHost (mislukt = run overslaan).
    2. Vrij RAM en vrije schijf op de host meten.
    3. Start-LFLabSession, met de totale duur.
    4. Wachten tot de VM's opgestart zijn (SettleSeconds) en opnieuw meten,
       plus de grootte van de sessiemap (differencing disks).
    5. Opruimen met Remove-LFLabSession, met de duur (tenzij -KeepSession).
    Resultaat: één object per run, ook als CSV in output/ (git-ignored).
    Leest de config rechtstreeks (Config/labforge.config.json) en meet op de host via
    Invoke-Command en CIM: Windows-only, net zoals de Hyper-V-provider.
.PARAMETER HostName
    Naam van de host zoals in de config (Hosts[].Name).
.PARAMETER TemplateName
    Template om uit te rollen. Standaard alpine-test.
.PARAMETER StudentCount
    Aantallen studenten, één run per aantal. Standaard 1, 5, 10.
.PARAMETER IncludeMax
    Voegt een laatste run toe met het maximum dat in het vrije RAM past (min ReserveMemoryMB).
.PARAMETER ReserveMemoryMB
    RAM dat vrij moet blijven voor de host bij -IncludeMax. Standaard 2048.
.PARAMETER SettleSeconds
    Wachttijd na de uitrol vóór de meting, zodat de VM's volledig opgestart zijn. Standaard 30.
.PARAMETER KeepSession
    Sessies niet opruimen na de meting.
.PARAMETER Credential
    Credential voor de host. Zonder deze parameter wordt hij uit de vault gehaald.
.OUTPUTS
    PSCustomObject (LabForge.ScaleResult) per run.
.EXAMPLE
    ./Tools/Measure-LFScale.ps1 -HostName LF-HV01 -StudentCount 1, 5, 10 -IncludeMax

    Drie runs plus een run met het maximum dat de host aankan.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$HostName,

    [ValidatePattern('^[a-z0-9-]{1,30}$')]
    [string]$TemplateName = 'alpine-test',

    [ValidateRange(1, 1000)]
    [int[]]$StudentCount = @(1, 5, 10),

    [switch]$IncludeMax,

    [ValidateRange(0, 1048576)]
    [int]$ReserveMemoryMB = 2048,

    [ValidateRange(0, 600)]
    [int]$SettleSeconds = 30,

    [switch]$KeepSession,

    [pscredential]$Credential
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Path $PSScriptRoot -Parent
Import-Module -Name (Join-Path $RepoRoot 'LabForge.psd1') -Force

# Config en host
$Config = Get-Content -Path (Join-Path $RepoRoot 'Config/labforge.config.json') -Raw | ConvertFrom-Json
$HostConfig = $Config.Hosts | Where-Object Name -eq $HostName
if (-not $HostConfig) {
    throw "Host '$HostName' niet gevonden in de config."
}
$IsRemote = $HostConfig.ComputerName -notin @('localhost', '.', [Environment]::MachineName)
if ($IsRemote -and -not $Credential) {
    $Credential = Get-Secret -Name "LabForge-Host-$HostName" -Vault $Config.SecretVault
}

# Meting op de host: vrij RAM, vrije schijf, grootte van de sessiemap
$MeasureBlock = {
    param($SessionRoot, $SessionId)
    $Os = Get-CimInstance -ClassName Win32_OperatingSystem
    $Drive = [System.IO.DriveInfo]::new([System.IO.Path]::GetPathRoot($SessionRoot))
    $DirBytes = 0
    if ($SessionId) {
        $SessionDir = Join-Path $SessionRoot $SessionId
        if (Test-Path -LiteralPath $SessionDir) {
            $DirBytes = (Get-ChildItem -LiteralPath $SessionDir -Recurse -File | Measure-Object -Property Length -Sum).Sum
        }
    }
    [pscustomobject]@{
        FreeMemoryMB  = [math]::Floor($Os.FreePhysicalMemory / 1KB)
        FreeDiskGB    = [math]::Round($Drive.AvailableFreeSpace / 1GB, 2)
        SessionDirMB  = [math]::Round($DirBytes / 1MB, 1)
    }
}
function Invoke-HostMeasure {
    param([string]$SessionId)
    $InvokeArgs = @{
        ScriptBlock  = $MeasureBlock
        ArgumentList = @($HostConfig.SessionRoot, $SessionId)
    }
    if ($IsRemote) {
        $InvokeArgs.ComputerName = $HostConfig.ComputerName
        $InvokeArgs.Credential = $Credential
    }
    Invoke-Command @InvokeArgs
}

$Template = Get-LFTemplate -Name $TemplateName
$MemoryPerStudentMB = (@($Template.machines) | Measure-Object -Property memoryMB -Sum).Sum

# Maximum dat in het vrije RAM past
$Counts = [System.Collections.Generic.List[int]]::new()
foreach ($Count in $StudentCount) { $Counts.Add($Count) }
if ($IncludeMax) {
    $Free = (Invoke-HostMeasure -SessionId $null).FreeMemoryMB
    $Max = [math]::Min(1000, [math]::Floor(($Free - $ReserveMemoryMB) / $MemoryPerStudentMB))
    Write-Information "Vrij RAM: $Free MB, reserve $ReserveMemoryMB MB, $MemoryPerStudentMB MB per student: max $Max studenten." -InformationAction Continue
    if ($Max -ge 1) { $Counts.Add([int]$Max) }
}

$Results = foreach ($Count in $Counts) {
    $SessionId = "SCALE-$Count"
    Write-Information "=== Run: $Count studenten (sessie $SessionId) ===" -InformationAction Continue

    # 1. Pre-checks
    $CheckParams = @{
        HostName     = $HostName
        Template     = $Template
        StudentCount = $Count
    }
    if ($Credential) { $CheckParams.Credential = $Credential }
    $Check = Test-LFHost @CheckParams
    if (-not $Check.Passed) {
        $Failed = ($Check.Checks | Where-Object Status -eq 'Error' | ForEach-Object Message) -join ' | '
        Write-Warning "Run $Count overgeslagen, pre-checks mislukt: $Failed"
        continue
    }

    # 2. Meting vooraf
    $Before = Invoke-HostMeasure -SessionId $null

    # 3. Uitrol
    $StartParams = @{
        HostName     = $HostName
        TemplateName = $TemplateName
        StudentCount = $Count
        SessionId    = $SessionId
    }
    if ($Credential) { $StartParams.Credential = $Credential }
    $Watch = [System.Diagnostics.Stopwatch]::StartNew()
    $Session = Start-LFLabSession @StartParams
    $Watch.Stop()
    $DeploySeconds = [math]::Round($Watch.Elapsed.TotalSeconds, 1)

    # 4. Meting na de uitrol
    Start-Sleep -Seconds $SettleSeconds
    $After = Invoke-HostMeasure -SessionId $SessionId

    $Students = @($Session.Students)
    $OkCount = @($Students | Where-Object Status -ne 'Error').Count
    $Durations = $Students | Measure-Object -Property DurationSeconds -Average -Maximum
    $Divider = [math]::Max($OkCount, 1)

    # 5. Opruimen
    $RemoveSeconds = $null
    $RemoveStatus = 'Behouden'
    if (-not $KeepSession) {
        $RemoveParams = @{
            HostName  = $HostName
            SessionId = $SessionId
            Confirm   = $false
        }
        if ($Credential) { $RemoveParams.Credential = $Credential }
        $Watch.Restart()
        $Removed = Remove-LFLabSession @RemoveParams
        $Watch.Stop()
        $RemoveSeconds = [math]::Round($Watch.Elapsed.TotalSeconds, 1)
        $RemoveStatus = $Removed.Status
    }

    [pscustomobject]@{
        PSTypeName           = 'LabForge.ScaleResult'
        Students             = $Count
        Ok                   = $OkCount
        ThrottleLimit        = $Config.ThrottleLimit
        DeploySeconds        = $DeploySeconds
        SecondsPerStudent    = [math]::Round($DeploySeconds / $Count, 1)
        StudentAvgSeconds    = [math]::Round($Durations.Average, 1)
        StudentMaxSeconds    = [math]::Round($Durations.Maximum, 1)
        RamUsedMB            = $Before.FreeMemoryMB - $After.FreeMemoryMB
        RamPerStudentMB      = [math]::Round(($Before.FreeMemoryMB - $After.FreeMemoryMB) / $Divider)
        DiskSessionMB        = $After.SessionDirMB
        DiskPerStudentMB     = [math]::Round($After.SessionDirMB / $Divider, 1)
        FreeMemoryAfterMB    = $After.FreeMemoryMB
        FreeDiskAfterGB      = $After.FreeDiskGB
        RemoveSeconds        = $RemoveSeconds
        RemoveStatus         = $RemoveStatus
    }
}

# CSV in output/ (git-ignored)
$OutputDir = Join-Path $RepoRoot 'output'
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
$CsvPath = Join-Path $OutputDir "schaaltest-$(Get-Date -Format 'yyyyMMdd-HHmmss').csv"
$Results | Export-Csv -Path $CsvPath -Delimiter ';' -Encoding utf8BOM
Write-Information "Resultaten: $CsvPath" -InformationAction Continue

$Results