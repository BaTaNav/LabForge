# LabForge

PowerShell-module om identieke labomgevingen per student te deployen op Hyper-V, te controleren en op te ruimen. GUI via Pode.Web.

## Structuur

| Map | Inhoud |
|---|---|
| `Public/` | Geëxporteerde functies (één per bestand, prefix `LF`) |
| `Private/` | Interne hulpfuncties |
| `Providers/HyperV/` | Hyper-V-implementatie (later uitbreidbaar met Proxmox) |
| `Templates/` | Labdefinities |
| `Schemas/` | Validatieschema's voor templates |
| `Config/` | Configuratie (`labforge.config.example.json` in git, echte config niet) |
| `GUI/` | Pode.Web-interface |
| `Tests/` | Pester-tests |
| `docs/` | Documentatie |

## Vereisten Hyper-V-host

- Windows Server met de rollen **Hyper-V** en **DHCP**
  ```powershell
  Install-WindowsFeature DHCP -IncludeManagementTools
  netsh dhcp add securitygroups
  Restart-Service DHCPServer
  ```
- Geen andere NAT op de host (WinNAT laat er maar één toe); controleer met `Get-NetNat`. LabForge maakt zelf de NAT `LabForge` (172.30.0.0/16) aan.
- PowerShell 7 met het endpoint `PowerShell.7` (`Enable-PSRemoting -Force` vanuit pwsh, via RDP).
- Basis-images in `ImageRoot` met het netwerk op **DHCP**.

## Host-credentials instellen (eenmalig per host)

LabForge bewaart de admin-credentials van een Hyper-V-host nooit in code of config, maar in een SecretManagement-vault.

### 1. Modules installeren en vault aanmaken

```powershell
Install-Module Microsoft.PowerShell.SecretManagement, Microsoft.PowerShell.SecretStore -Scope CurrentUser
Register-SecretVault -Name LabForge -ModuleName Microsoft.PowerShell.SecretStore
```

Bij het eerste gebruik vraagt SecretStore om een wachtwoord voor de vault te kiezen.

### 2. Credential van de host opslaan

```powershell
Import-Module .\LabForge.psd1 -Force
Set-LFHostCredential -HostName <hostnaam> -Credential (Get-Credential -UserName '<hostnaam>\Administrator')
```

`<hostnaam>` moet exact overeenkomen met de hostnaam in de config.

### 3. TrustedHosts instellen (enkel als je pc niet in een domein zit)

In PowerShell **als administrator**:

```powershell
Set-Item WSMan:\localhost\Client\TrustedHosts -Value '<hostnaam>' -Concatenate -Force
```

Op de Hyper-V-host moet remoting aan staan (`Enable-PSRemoting -Force`).

### 4. Controleren

```powershell
$cred = & (Get-Module LabForge) { Get-LFHostCredential -HostName <hostnaam> }
Invoke-Command -ComputerName <hostnaam> -Credential $cred -ScriptBlock { hostname }
```

Dit moet de naam van de host teruggeven.

## Gebruik

```powershell
Import-Module .\LabForge.psd1 -Force
Get-LFVersion
Invoke-Pester .\Tests
```

## Workflow

- `main` is beschermd: enkel via pull request.
- Code: werk op `feature/<naam>`, merge via PR.
- Documentatie: werk op `docs/<naam>`, merge via PR.