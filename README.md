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

## Configuratie (eenmalig)

Kopieer het voorbeeld en vul je host(s) in:

```powershell
Copy-Item .\Config\labforge.config.example.json .\Config\labforge.config.json
```

| Veld | Betekenis |
|---|---|
| `Hosts[].Name` | Naam waarmee je de host kiest (in CLI en GUI) |
| `Hosts[].ComputerName` | DNS-naam of IP van de Hyper-V-host (`localhost` voor deze pc) |
| `Hosts[].ImageRoot` / `SessionRoot` | Map met de basis-images / map voor de sessies op de host |
| `Ports.Start` / `End` | Poortbereik voor de toegang van studenten (één poort per dienst per student) |
| `ThrottleLimit` | Aantal studenten dat tegelijk uitgerold wordt |
| `MemoryOverheadMB` / `MemoryReserveMB` | Extra RAM per VM / RAM dat vrij blijft voor de host (pre-check) |

De echte config staat niet in Git. De basis-images maak je met [docs/images-bouwen.md](docs/images-bouwen.md).

## Een labo geven: stappen voor de leerkracht

Alles kan via de **GUI** of via de **CLI**. Start altijd eerst de module (in de map van LabForge):

```powershell
Import-Module .\LabForge.psd1 -Force
```

Bij het eerste commando vraagt de vault om zijn wachtwoord.

### 1. Klaslijst voorbereiden

Een CSV met de kolommen `StudentId` en `Name` (zie [Examples/klaslijst-voorbeeld.csv](Examples/klaslijst-voorbeeld.csv)):

```csv
StudentId,Name
r0123456,Jan Peeters
r0234567,Sara Janssens
```

Bewaard vanuit Excel met Belgische instellingen? Dan is het scheidingsteken `;`. Zonder klaslijst kan je ook gewoon een aantal studenten opgeven (`student01`, `student02`, ...).

Controleren vooraf (lege rijen, dubbels, ongeldige tekens):

```powershell
Import-LFClassList -Path .\klas.csv -Delimiter ';'
```

### 2. Labo kiezen en host controleren (pre-checks)

```powershell
Get-LFTemplate | Select-Object name, displayName
$t = Get-LFTemplate -Name ethical-hacking
(Test-LFHost -HostName LF-HV01 -Template $t -StudentCount 20).Checks
```

De pre-checks kijken na: bereikbaarheid, Hyper-V, basis-images, geheugen, CPU, schijf en vrije poorten. Bij een `Error` wordt er niets uitgerold.

**GUI:** pagina **Uitrollen** → kies template en host → aantal of klaslijst → **Pre-checks uitvoeren**. De resultaten verschijnen in de kaart *Pre-checks*.

### 3. Uitrollen

```powershell
$s = Start-LFLabSession -HostName LF-HV01 -TemplateName ethical-hacking -ClassListPath .\klas.csv -Delimiter ';' -SessionId EH-3A
$s.Students | Select-Object StudentId, Status, Reason
```

- Zonder klaslijst: `-StudentCount 20` in plaats van `-ClassListPath`.
- Eerst zien wat er zou gebeuren, zonder iets aan te maken: voeg `-WhatIf` toe.
- Status per student: `OK`, `Warning` (VM draait, maar bv. het wachtwoord kon niet gezet worden) of `Error` (die student is opgeruimd; de anderen gaan gewoon door).

**GUI:** pagina **Uitrollen** → **Uitrollen**. De tabel *Voortgang per student* toont de uitrol live.

### 4. Toegangsfiches uitdelen

Na de uitrol maakt LabForge in `output\` twee bestanden:

| Bestand | Voor wie |
|---|---|
| `<sessie>-toegang.html` | Printbaar, één fiche per student: adres, poort, login, wachtwoord en het commando (`ssh -p ...` of `mstsc /v:...`) |
| `<sessie>-toegang.csv` | Overzicht voor de leerkracht |

De bestanden bevatten wachtwoorden: deel elke fiche enkel met die student, en zet ze niet in Git.

**GUI:** pagina **Uitrollen** → *Toegangsfiches downloaden* (sessie-id + HTML of CSV).

### 5. Status opvolgen tijdens de les

```powershell
Get-LFLabSession -HostName LF-HV01
(Get-LFLabSession -HostName LF-HV01 -SessionId EH-3A).Students | Format-Table
```

Status per student: `Running`, `Stopped`, `Partial` (niet alle VM's draaien), `RolledBack` (uitrol mislukt en opgeruimd) of `Error` (een VM ontbreekt).

**GUI:** pagina **Status**.

### 6. Opruimen na de les

```powershell
Remove-LFLabSession -HostName LF-HV01 -SessionId EH-3A -WhatIf   # eerst kijken
Remove-LFLabSession -HostName LF-HV01 -SessionId EH-3A
```

Enkel resources met de LabForge-markering van die sessie worden verwijderd: VM's, schijven, netwerken (switch, DHCP-scope, NAT-regels), het manifest en de toegangsfiches. Andere VM's op de host blijven staan. Ook na een afgebroken uitrol (crash, Ctrl+C) vindt het opruimen alles terug.

**GUI:** pagina **Opruimen** → *Sessie controleren* → lijst nakijken → **Definitief opruimen**.

### De GUI starten

```powershell
Start-LFGui
```

Open daarna http://localhost:8085. De GUI is standaard enkel bereikbaar vanaf deze pc. Vereist: Pode (2.8+) en Pode.Web (0.8.3+).

### Veelvoorkomende meldingen

| Melding | Oplossing |
|---|---|
| Student: *"REMOTE HOST IDENTIFICATION HAS CHANGED"* bij SSH | Normaal bij een nieuwe sessie op dezelfde poort: `ssh-keygen -R "[<host>]:<poort>"` |
| Pre-check `Geheugen` = Error | Minder studenten, of een host met meer RAM. De melding toont de berekening |
| GUI start niet: *"Web RunspacePool failed to load"* | Een kapotte module in je PowerShell-profiel (bv. Terminal-Icons): `Remove-Module <naam>` en opnieuw starten |

## Meer documentatie

| Document | Inhoud |
|---|---|
| [docs/design.md](docs/design.md) | Ontwerpkeuzes, proof of concepts en testresultaten |
| [docs/images-bouwen.md](docs/images-bouwen.md) | Basis-images bouwen voor het labo Ethical Hacking |
| [docs/schaaltest.md](docs/schaaltest.md) | Metingen en doorrekening naar een volledige klas |
| [docs/provider-toevoegen.md](docs/provider-toevoegen.md) | Een nieuwe provider toevoegen (bv. Proxmox) |

## Tests

```powershell
Invoke-Pester -Path .\Tests -Output Normal
```

## Workflow

- `main` is beschermd: enkel via pull request.
- Code: werk op `feature/<naam>`, merge via PR.
- Documentatie: werk op `docs/<naam>`, merge via PR.