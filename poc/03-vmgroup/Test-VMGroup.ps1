# PoC 3 - VM-groepen als alternatief voor Notes-markering
param(
    [Parameter(Mandatory)][string]$ComputerName,
    [Parameter(Mandatory)][pscredential]$Credential
)

$script = {
    $base    = 'C:\LabForge\Base\alpine-base.vhdx'
    $session = 'C:\LabForge\Sessions'
    $result  = [ordered]@{}

    # 1. Twee test-VM's aanmaken
    $vms = foreach ($i in 1..2) {
        $name = "LF-poc3-$i"
        $vhd  = Join-Path $session "$name.vhdx"
        New-VHD -Differencing -ParentPath $base -Path $vhd | Out-Null
        New-VM -Name $name -Generation 2 -MemoryStartupBytes 512MB -VHDPath $vhd -SwitchName 'LF-Build'
    }

    # 2. Groep aanmaken en VM's toevoegen
    $group = New-VMGroup -Name 'LF-poc3' -GroupType VMCollectionType
    Add-VMGroupMember -VMGroup $group -VM $vms
    $result.GroepLeden = ((Get-VMGroup -Name 'LF-poc3').VMMembers.Name) -join ', '

    # 3. Kan je vanuit een VM zien tot welke groep hij behoort?
    $result.GroepVanuitVM = ((Get-VM 'LF-poc3-1').Groups.Name) -join ', '

    # 4. Kan een vSwitch lid worden van een groep?
    $result.SwitchAlsLid = if ((Get-Command Add-VMGroupMember).Parameters.Keys -contains 'VMSwitch') { 'Ja' } else { 'Nee (enkel VM''s of andere groepen)' }

    # 5. Kan een groep extra info (sessie-id, student) bevatten?
    $result.GroepEigenschappen = ((Get-VMGroup -Name 'LF-poc3') | Get-Member -MemberType Property).Name -join ', '

       # 6. Groep verwijderen: eerst leden eruit halen (verwijderen faalt als de groep niet leeg is)
    try {
        Remove-VMGroup -Name 'LF-poc3' -Force -ErrorAction Stop
        $result.GroepVerwijderenMetLeden = 'Gelukt'
    }
    catch {
        $result.GroepVerwijderenMetLeden = "Faalt: $($_.Exception.Message.Split([Environment]::NewLine)[0])"
        $g = Get-VMGroup -Name 'LF-poc3'
        Remove-VMGroupMember -VMGroup $g -VM $g.VMMembers
        Remove-VMGroup -Name 'LF-poc3' -Force
    }
    $result.VMsNaGroepVerwijderen = (Get-VM -Name 'LF-poc3-*').Count

    # Opruimen
    Get-VM -Name 'LF-poc3-*' | ForEach-Object {
        $disk = (Get-VMHardDiskDrive -VM $_).Path
        Remove-VM -VM $_ -Force
        Remove-Item $disk -Force
    }

    [pscustomobject]$result
}

Invoke-Command -ComputerName $ComputerName -Credential $Credential -ConfigurationName PowerShell.7 -ScriptBlock $script