# PoC 2 - sequentieel vs ForEach-Object -Parallel bij aanmaken van VM's
param(
    [Parameter(Mandatory)][string]$ComputerName,
    [Parameter(Mandatory)][pscredential]$Credential,
    [int]$Count = 4,
    [int]$ThrottleLimit = 4
)

$script = {
    param($Count, $ThrottleLimit)

    $base    = 'C:\LabForge\Base\alpine-base.vhdx'
    $session = 'C:\LabForge\Sessions'

    # Sequentieel
    $seq = Measure-Command {
        foreach ($i in 1..$Count) {
            $name = "LF-poc-seq-$i"
            $vhd  = Join-Path $session "$name.vhdx"
            New-VHD -Differencing -ParentPath $base -Path $vhd | Out-Null
            New-VM -Name $name -Generation 2 -MemoryStartupBytes 512MB -VHDPath $vhd -SwitchName 'LF-Build' | Out-Null
            Set-VM -Name $name -Notes 'LabForge;session=poc2;mode=seq'
        }
    }

    # Parallel (paden via pipeline-object, want $using: wordt door Invoke-Command al lokaal opgelost)
    $par = Measure-Command {
        1..$Count | ForEach-Object {
            [pscustomobject]@{ Index = $_; Base = $base; Session = $session }
        } | ForEach-Object -ThrottleLimit $ThrottleLimit -Parallel {
            $name = "LF-poc-par-$($_.Index)"
            $vhd  = Join-Path $_.Session "$name.vhdx"
            New-VHD -Differencing -ParentPath $_.Base -Path $vhd | Out-Null
            New-VM -Name $name -Generation 2 -MemoryStartupBytes 512MB -VHDPath $vhd -SwitchName 'LF-Build' | Out-Null
            Set-VM -Name $name -Notes 'LabForge;session=poc2;mode=par'
        }
    }

    $aantal = (Get-VM | Where-Object Notes -like 'LabForge;session=poc2*').Count

    # Opruimen op basis van Notes (niet op naam)
    Get-VM | Where-Object Notes -like 'LabForge;session=poc2*' | ForEach-Object {
        $disk = (Get-VMHardDiskDrive -VM $_).Path
        Remove-VM -VM $_ -Force
        Remove-Item $disk -Force
    }

    [pscustomobject]@{
        Aantal         = $Count
        ThrottleLimit  = $ThrottleLimit
        SequentieelSec = [math]::Round($seq.TotalSeconds, 1)
        ParallelSec    = [math]::Round($par.TotalSeconds, 1)
        AangemaakteVMs = $aantal
    }
}

Invoke-Command -ComputerName $ComputerName -Credential $Credential -ConfigurationName PowerShell.7 `
    -ScriptBlock $script -ArgumentList $Count, $ThrottleLimit