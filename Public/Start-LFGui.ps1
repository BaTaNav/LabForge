function Start-LFGui {
    <#
    .SYNOPSIS
        Start de webinterface van LabForge (Pode.Web).
    .DESCRIPTION
        Controleert of Pode (2.8+) en Pode.Web (0.8.3+) geïnstalleerd zijn, haalt de
        host-credentials één keer op uit de vault (de vault kan in de GUI geen wachtwoord
        vragen) en start een Pode-server met de pagina's uit GUI/Pages.
        Credentials blijven enkel in het geheugen van de server (Pode-state).
        De pagina's draaien in Pode-runspaces met enkel de publieke LabForge-functies
        (Import-PodeModule): de GUI bevat geen logica. Standaard enkel via localhost.
        Stoppen met Ctrl+C.
    .PARAMETER Address
        Adres waarop de GUI luistert. Standaard localhost (enkel deze pc).
    .PARAMETER Port
        Poort van de GUI. Standaard 8085.
    .EXAMPLE
        Start-LFGui

        Start de GUI op http://localhost:8085.
    #>
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Address = 'localhost',

        [ValidateRange(1024, 65535)]
        [int]$Port = 8085
    )

    # Vereiste modules
    $requirements = @(
        @{ Name = 'Pode'; Version = [version]'2.8.0' }
        @{ Name = 'Pode.Web'; Version = [version]'0.8.3' }
    )
    foreach ($req in $requirements) {
        $found = Get-Module -ListAvailable -Name $req.Name | Sort-Object Version -Descending | Select-Object -First 1
        if (-not $found -or $found.Version -lt $req.Version) {
            throw "Module $($req.Name) $($req.Version) of hoger ontbreekt. Installeer: Install-Module $($req.Name) -Scope CurrentUser"
        }
    }

    if ($Address -notin @('localhost', '127.0.0.1', '::1')) {
        Write-Warning "De GUI is bereikbaar vanaf het netwerk op ${Address}:$Port, zonder aanmelding."
    }

    # Hosts en credentials één keer ophalen (vraagt hier in de console het vault-wachtwoord)
    $config = Get-LFConfig
    $script:LFGuiHosts = @($config.Hosts | ForEach-Object Name)
    $script:LFGuiCredentials = @{}
    foreach ($h in @($config.Hosts)) {
        if ($h.ComputerName -in @('localhost', '.', $env:COMPUTERNAME)) { continue }
        try {
            $script:LFGuiCredentials[$h.Name] = Get-LFHostCredential -HostName $h.Name -VaultName $config.SecretVault
        }
        catch {
            Write-Warning "Geen credential voor host '$($h.Name)': $($_.Exception.Message)"
        }
    }

    # -Global: anders worden Pode en Pode.Web geneste modules van LabForge,
    # en vindt Pode.Web zijn eigen templatemap niet (Get-Module Pode.Web geeft dan niets)
    Import-Module -Name Pode, Pode.Web -Global -ErrorAction Stop

    # Script-variabelen: de server-scriptblock hieronder hoort bij de module en kan ze lezen
    $script:LFGuiAddress = $Address
    $script:LFGuiPort = $Port
    $script:LFGuiManifest = Join-Path $script:LFModuleRoot 'LabForge.psd1'
    $script:LFGuiPages = Join-Path $script:LFModuleRoot 'GUI/Pages'

    Write-LFLog -Message "GUI gestart op http://${Address}:$Port" -Level Info

    Start-PodeServer -ScriptBlock {
        Add-PodeEndpoint -Address $script:LFGuiAddress -Port $script:LFGuiPort -Protocol Http
        # Volledige fouten (met details) naar de console van de GUI, niet naar de browser
        New-PodeLoggingMethod -Terminal | Enable-PodeErrorLogging

        # Enkel de publieke LabForge-functies in de Pode-runspaces
        Import-PodeModule -Path $script:LFGuiManifest

        # Gedeelde state (enkel in het geheugen)
        Set-PodeState -Name 'LFHosts' -Value $script:LFGuiHosts | Out-Null
        Set-PodeState -Name 'LFCredentials' -Value $script:LFGuiCredentials | Out-Null
        Set-PodeState -Name 'LFDeployments' -Value ([hashtable]::Synchronized(@{})) | Out-Null
        Set-PodeState -Name 'LFRemovals' -Value ([hashtable]::Synchronized(@{})) | Out-Null

        Use-PodeWebTemplates -Title 'LabForge' -Theme Dark


        foreach ($page in Get-ChildItem -Path $script:LFGuiPages -Filter '*.ps1' | Sort-Object Name) {
            . $page.FullName
        }
    }
}