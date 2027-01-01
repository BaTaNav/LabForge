function Test-LFHost {
    <#
    .SYNOPSIS
        Voert de pre-checks uit op een host uit de config, voor een template en een aantal studenten.
    .DESCRIPTION
        Zoekt de host op in de config, bepaalt de provider (Resolve-LFProviderName),
        haalt de credential uit de vault (niet nodig voor localhost) en roept de
        Test-operatie van de provider aan. Geeft altijd een resultaatobject terug
        (HostName, ComputerName, Passed, Checks, UsedPorts), ook als de credential ontbreekt.
    .PARAMETER HostName
        Naam van de host zoals in de config (Hosts[].Name).
    .PARAMETER Template
        Template-object (uit Get-LFTemplate).
    .PARAMETER StudentCount
        Aantal studenten waarvoor de host moet volstaan.
    .PARAMETER Ports
        Poorten die vrij moeten zijn (uit Get-LFPortAssignment).
    .PARAMETER Credential
        Credential voor de host. Zonder deze parameter wordt hij uit de vault gehaald.
    .PARAMETER Config
        Configobject (uit Get-LFConfig). Zonder deze parameter wordt de config ingelezen.
    .EXAMPLE
        $t = Get-LFTemplate | Where-Object name -eq 'ethical-hacking'
        Test-LFHost -HostName LF-HV01 -Template $t -StudentCount 5
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [Parameter(Mandatory)]
        [pscustomobject]$Template,

        [Parameter(Mandatory)]
        [ValidateRange(1, 1000)]
        [int]$StudentCount,

        [int[]]$Ports = @(),

        [pscredential]$Credential,

        [pscustomobject]$Config
    )

    if (-not $Config) { $Config = Get-LFConfig }

    $hostConfig = $Config.Hosts | Where-Object Name -eq $HostName
    if (-not $hostConfig) {
        throw "Host '$HostName' niet gevonden in de config. Beschikbaar: $($Config.Hosts.Name -join ', ')"
    }

    $providerName = Resolve-LFProviderName -Template $Template -HostConfig $hostConfig
    $provider = Get-LFProvider -Name $providerName

    # Credential enkel nodig voor een host op afstand
    $isLocal = $hostConfig.ComputerName -in @('localhost', '.', $env:COMPUTERNAME)
    if (-not $isLocal -and -not $Credential) {
        try {
            $Credential = Get-LFHostCredential -HostName $hostConfig.Name -VaultName $Config.SecretVault
        }
        catch {
            $errorMessage = $_.Exception.Message
            Write-LFLog -Message "Pre-check ${HostName}: $errorMessage" -Level Warning
            return [pscustomobject]@{
                HostName     = $hostConfig.Name
                ComputerName = $hostConfig.ComputerName
                Passed       = $false
                Checks       = @([pscustomobject]@{ Name = 'Credential'; Status = 'Error'; Message = $errorMessage })
                UsedPorts    = @()
            }
        }
    }

    $parameters = @{
        HostConfig   = $hostConfig
        Template     = $Template
        StudentCount = $StudentCount
        Ports        = $Ports
    }
    if ($Credential) { $parameters.Credential = $Credential }

        # Geheugeninstellingen uit de config (optioneel; anders de standaard van de provider)
    foreach ($setting in 'MemoryOverheadMB', 'MemoryReserveMB') {
        if ($Config.PSObject.Properties[$setting]) { $parameters[$setting] = $Config.$setting }
    }

    $result = Invoke-LFProvider -Provider $provider -Operation Test -Parameters $parameters

    if ($result.Passed) {
        Write-LFLog -Message "Pre-check ${HostName}: geslaagd." -Level Info
    }
    else {
        $failed = @($result.Checks | Where-Object Status -eq 'Error' | ForEach-Object Name)
        Write-LFLog -Message "Pre-check ${HostName}: mislukt ($($failed -join ', '))." -Level Warning
    }

    $result
}