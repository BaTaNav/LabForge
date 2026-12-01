function Get-LFHostCredential {
    <#
    .SYNOPSIS
        Haalt de credential van een Hyper-V-host op uit SecretManagement.
    .DESCRIPTION
        Credentials staan nooit in code of config, enkel in een SecretManagement-vault.
        De naam van de secret is 'LabForge-Host-<HostName>'.
    .PARAMETER HostName
        Naam van de Hyper-V-host.
    .PARAMETER VaultName
        Naam van de vault (standaard 'LabForge').
    .EXAMPLE
        $cred = Get-LFHostCredential -HostName 'HV01'
    .LINK
        https://learn.microsoft.com/powershell/utility-modules/secretmanagement/overview
    #>
    [CmdletBinding()]
    [OutputType([pscredential])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$HostName,

        [ValidateNotNullOrEmpty()]
        [string]$VaultName = 'LabForge'
    )

    if (-not (Get-Command Get-Secret -ErrorAction SilentlyContinue)) {
        throw 'Module Microsoft.PowerShell.SecretManagement ontbreekt. Installeer: Install-Module Microsoft.PowerShell.SecretManagement, Microsoft.PowerShell.SecretStore -Scope CurrentUser'
    }

    $secretName = "LabForge-Host-$HostName"
    try {
        $cred = Get-Secret -Name $secretName -Vault $VaultName -ErrorAction Stop
    }
    catch {
        throw "Geen credential voor host '$HostName' (secret '$secretName' in vault '$VaultName'). Sla die eerst op met: Set-LFHostCredential -HostName $HostName -Credential (Get-Credential)"
    }

    if ($cred -isnot [pscredential]) {
        throw "Secret '$secretName' is geen PSCredential."
    }
    $cred
}