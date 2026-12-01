function Set-LFHostCredential {
    <#
    .SYNOPSIS
        Slaat de credential van een Hyper-V-host op in SecretManagement.
    .PARAMETER HostName
        Naam van de Hyper-V-host.
    .PARAMETER Credential
        Admin-credential voor de host.
    .PARAMETER VaultName
        Naam van de vault (standaard 'LabForge').
    .EXAMPLE
        Set-LFHostCredential -HostName 'HV01' -Credential (Get-Credential)
    #>
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [Parameter(Mandatory)]
        [pscredential]$Credential,

        [ValidateNotNullOrEmpty()]
        [string]$VaultName = 'LabForge'
    )

    try {
        $null = Get-SecretVault -Name $VaultName -ErrorAction Stop
    }
    catch {
        throw "Vault '$VaultName' bestaat niet. Maak die aan met: Register-SecretVault -Name $VaultName -ModuleName Microsoft.PowerShell.SecretStore"
    }

    $secretName = "LabForge-Host-$HostName"
    if ($PSCmdlet.ShouldProcess($HostName, "Credential opslaan in vault '$VaultName'")) {
        Set-Secret -Name $secretName -Secret $Credential -Vault $VaultName -ErrorAction Stop
        Write-Verbose "Credential voor '$HostName' opgeslagen als '$secretName'."
    }
}