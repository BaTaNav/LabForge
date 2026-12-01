# Design-logboek LabForge

Per keuze: wat getest is, het resultaat, wat weerhouden is en waarom.

---

## 2026-11-17 — Testomgeving Hyper-V

### Keuze testhost
| Getest | Resultaat |
|---|---|
| Eigen pc (Windows 11 Pro) | Hyper-V aanwezig, maar `Get-VMHost` gaf "geen rechten" en remoting naar `localhost` faalde (fout 0x8009030e bij aanmelden met Microsoft-account) |
| Home server met Windows Server 2025 Datacenter (LF-HV01) | Hyper-V geïnstalleerd en bereikbaar via PowerShell-remoting |

**Weerhouden:** home server LF-HV01.
**Waarom:** sluit aan bij de echte situatie (LabForge op de pc stuurt een aparte host aan via remoting). Later uit te breiden naar Azure.

**Specs LF-HV01:** 8 logische cores, 8 GB RAM, 88 GB vrij op C:.
→ RAM is de beperkende factor; geschikt voor tests met een beperkt aantal kleine VM's.

### Toegang tot de host van op afstand
| Getest | Resultaat |
|---|---|
| Tailscale + RDP | Werkt |
| Tailscale + PowerShell-remoting (WinRM, poort 5985) | Werkt, na toevoegen van het Tailscale-IP aan `TrustedHosts` op de client |

**Weerhouden:** Tailscale.
**Waarom:** geen poorten open op de router nodig (RDP/WinRM niet blootgesteld aan internet).

**Problemen onderweg:**
- WinRM-service op de Windows 11-client stond niet gestart → `WSMan:`-provider onbruikbaar. Opgelost met `Start-Service WinRM` en `StartupType Automatic`.
- Werkgroep (geen domein) → `TrustedHosts` op de client verplicht.

### Basis-image
| Getest | Resultaat |
|---|---|
| Alpine Linux 3.24 (virt-ISO), Gen 2 VM, 512 MB RAM, 4 GB VHDX | Installatie OK, opstart snel |
| Secure Boot aan | Uitgezet (`Set-VMFirmware -EnableSecureBoot Off`) |
| IP-rapportering naar Hyper-V zonder `hvtools` | `Key-Value Pair Exchange` = **No Contact**, geen IP zichtbaar in `Get-VM` |
| Met `hvtools` (`hv_kvp_daemon`) | IP zichtbaar in `Get-VM` |

![Test-VM met Notes en IP](img/testomgeving-vm.png)

**Weerhouden:** `alpine-base.vhdx` als read-only parent, met `hvtools`.

### Differencing disks
| Getest | Resultaat |
|---|---|
| `New-VHD -Differencing` op basis van `alpine-base.vhdx` | Kind-VHDX na opstart: 36 MB |

**Weerhouden:** differencing disks per student.
**Waarom:** weinig schijfruimte per student en snelle aanmaak.

### Netwerk (build)
| Getest | Resultaat |
|---|---|
| Internal switch `LF-Build` + `New-NetNat` (192.168.250.0/24) | VM heeft internet en is bereikbaar vanaf de host (ping OK) |

**Opmerking:** alle klonen erven het vaste IP 192.168.250.10 uit de basis-image → vereist een geïsoleerde switch per student (zie kaart "Geïsoleerd netwerk per student").

### Markering van resources via Notes
| Getest | Resultaat |
|---|---|
| `Set-VM -Notes 'LabForge;session=test;student=01'` | Notes zichtbaar via `Get-VM` |
| `New-VMSwitch -Notes 'LabForge;role=build'` | Switch aangemaakt met Notes |

![Hyper-V Manager met LF-test01](img/testomgeving-vm.png)

### Vaststelling: dubbele VM-namen
Een commando per ongeluk twee keer uitvoeren maakte **twee VM's met dezelfde naam** (`LF-test01`) aan. Hyper-V verbiedt dat niet.

**Gevolg voor het ontwerp:**
- Pre-check: controleren of een VM-naam al bestaat vóór aanmaak.
- Opruimen op basis van VM-Id + Notes-markering, nooit enkel op naam.

---

## 2026-11-17 — PoC 1: templateformaat

Code: `poc/01-json-schema/`

| Formaat | Inlezen | Validatie | Commentaar mogelijk | Externe module |
|---|---|---|---|---|
| JSON + schema | `Test-Json` / `ConvertFrom-Json` (ingebouwd in PS7) | Ja, via `Test-Json -SchemaFile` | Nee (enkel `$comment` / `description` in schema) | Nee |
| PSD1 | `Import-PowerShellDataFile` | Nee, alles manueel | Ja (`#`) | Nee |
| YAML | `ConvertFrom-Yaml` | Nee | Ja (`#`) | Ja (`powershell-yaml`) |

**Resultaat validatie (JSON):**
- Geldige template → `True`
- Ongeldige template → `The JSON is not valid with the schema: Required properties ["memoryMB"] are not present at '/machines/0'`
- Foutmelding noemt het veld én de locatie.
- Slechts de eerste fout wordt getoond, hoewel het bestand er drie bevatte.

![Output PoC 1](img/poc1-json.png)

**Weerhouden:** JSON + JSON Schema.
**Waarom:** enige optie met ingebouwde validatie en duidelijke foutmeldingen, zonder externe dependency.

**Nadelen / op te volgen:**
- Geen commentaar in JSON → `description`-velden voorzien in het schema.
- Alle fouten tegelijk tonen uitzoeken in `Test-LFTemplate`.

---

## 2026-11-17 — PoC 2: parallelle uitrol

Code: `poc/02-parallel/`
Test: VM's aanmaken (differencing disk + VM + Notes), niet gestart, op LF-HV01 via remoting.

| VM's | Sequentieel | `ForEach-Object -Parallel` (ThrottleLimit 4) |
|---|---|---|
| 4 | 12,2 s | 4,4 s |
| 8 | 21,7 s | 8,4 s |

![Output PoC 2](img/poc2-parallel.png)

**Weerhouden:** `ForEach-Object -Parallel` met `ThrottleLimit` uit config.
**Waarom:** ±2,6–2,8× sneller bij aanmaak; schaalt beter naarmate er meer studenten zijn.

**Vaststellingen:**
- Windows Server 2025 heeft standaard enkel PowerShell 5.1-remoting. `-Parallel` vereist PS7 → PS7 installeren én endpoint `PowerShell.7` registreren (`Enable-PSRemoting` vanuit pwsh). Registreren via RDP, niet via remoting (WinRM herstart).
  → pre-check in `Test-LFHost`.
- `$using:` in een `-Parallel`-blok binnen `Invoke-Command` wordt al lokaal (op de client) opgelost → fout. Opgelost door waarden via pipeline-objecten door te geven.
- Opruimen op basis van Notes (`LabForge;session=poc2*`) verwijderde alle 2×N VM's + disks correct.

**Kanttekening:** de sequentiële test liep telkens eerst; mogelijk beïnvloedt dat de meting licht.


---

## 2026-11-17 — PoC 3: VM-groepen vs Notes-markering

Code: `poc/03-vmgroup/`

| Vraag | VM-groep (`New-VMGroup`) | Notes-markering |
|---|---|---|
| Sessie terugvinden vanuit VM | Ja (`(Get-VM).Groups`) | Ja (`(Get-VM).Notes`) |
| vSwitch markeren | **Nee**, enkel VM's of andere groepen | Ja (`New-VMSwitch -Notes`) |
| Extra info (sessie, student) | Enkel via groepsnaam | Ja, vrij tekstveld |
| Groep verwijderen met leden | **Faalt** (0x800710D3), eerst leden verwijderen | n.v.t. |
| VM's na verwijderen groep | Blijven bestaan | n.v.t. |

![Output PoC 3](img/poc3-vmgroup.png)

**Weerhouden:** Notes-markering.
**Waarom:** werkt voor VM's én switches, kan sessie- en student-id bevatten, en vraagt geen extra objecten die zelf ook opgeruimd moeten worden.

**Mogelijk later:** VM-groep per sessie als *extra* hulpmiddel (bv. alle VM's van een sessie in één keer starten/stoppen), maar niet als bron van waarheid voor opruimen.

---

## 2026-11-17 — PoC 4: GUI-technologie

Code: `poc/04-gui/`
Test: zelfde knop in beide GUI's → roept `Get-LFVersion` aan + 5 s wachten (simuleert trage uitrol).

| | Pode.Web | WinForms |
|---|---|---|
| Werkte meteen | Ja, geen fouten | Ja, geen fouten |
| Regels code (incl. commentaar) | 20 | 19 |
| Blijft reageren tijdens 5 s actie | Ja | **Nee**, venster bevriest tot de actie klaar is |
| Uitzicht | Moderne webinterface (dark theme, cards, toast-melding) | Basic Windows-venster met knop |
| Gebruik vanaf andere toestellen | Via browser (mits endpoint opengezet) | Enkel lokaal op Windows |
| Module-functies aanroepen | Via `Import-PodeModule` (eigen runspaces) | Rechtstreeks |
| Extra dependency | Modules `Pode` + `Pode.Web` | Geen (ingebouwd in Windows) |

![Pode.Web met toast-melding](img/poc4-podeweb.png)

![WinForms bevroren (Not responding)](img/poc4-winforms.png)

**Weerhouden:** Pode.Web.
**Waarom:** voor nagenoeg dezelfde hoeveelheid code een duidelijk mooiere interface, bruikbaar via de browser, en de GUI blijft reageren tijdens trage acties. Bij WinForms zou een uitrol van meerdere minuten het venster volledig laten bevriezen, tenzij je extra code schrijft met runspaces/jobs.

**Aandachtspunt:** scriptblocks in Pode.Web draaien in aparte runspaces → module moet via `Import-PodeModule` geladen worden; variabelen/credentials niet zomaar beschikbaar.

---

## 2026-12-01 — Poorttoewijzing, wachtwoorden & host-credentials

### Poorttoewijzing (`Get-LFPortAssignment`)
| Getest (Pester) | Resultaat |
|---|---|
| 30 studenten in bereik 50000–50100 | Elke student een unieke poort, allemaal binnen bereik |
| 3 poorten per student | 30 unieke poorten, 3 per student |
| Uitgesloten poorten (`-ExcludePort`) | Worden overgeslagen |
| Bereik te klein / einde vóór begin / dubbele student-id | Duidelijke foutmelding |

**Weerhouden:** poorten in volgorde uitdelen binnen het bereik uit de config; poorten die al in gebruik zijn kunnen via `-ExcludePort` uitgesloten worden.
**Waarom:** eenvoudig, voorspelbaar en makkelijk te testen. Dubbele student-id's worden hoofdletterongevoelig geweigerd, net als VM-namen in Hyper-V.

### Wachtwoordgenerator (`New-LFPassword`)
| Overwogen | Cryptografisch veilig |
|---|---|
| `Get-Random` | Nee (pseudo-random, niet bedoeld voor wachtwoorden) |
| `System.Security.Cryptography.RandomNumberGenerator` | Ja (CSPRNG uit .NET) |

| Getest (Pester) | Resultaat |
|---|---|
| Lengte 16 (standaard), 12, 32, 128 | Correct |
| Lengte < 12 | Geweigerd |
| Elke tekenklasse aanwezig (50 wachtwoorden) | Ja |
| Verwarrende/problematische tekens (`0 O 1 l I " ' , < > & $`) | Komen niet voor |
| 100 wachtwoorden genereren | Allemaal verschillend |

**Weerhouden:** `RandomNumberGenerator.GetInt32()`, minstens 1 hoofdletter, kleine letter, cijfer en symbool, daarna geschud (Fisher-Yates).
**Waarom:** veilig voor wachtwoorden van studentomgevingen en voldoet aan de Windows-complexiteitsregels. Verwarrende tekens weggelaten omdat het wachtwoord op een toegangsfiche komt; tekens die CSV/HTML/XML kunnen breken weggelaten.

### Host-credentials via SecretManagement
| Overwogen | Opmerking |
|---|---|
| Credentials in config of code | Komen vroeg of laat in Git terecht |
| `Export-Clixml` | Enkel Windows, gekoppeld aan één gebruiker, zelf bestand beheren |
| SecretManagement + SecretStore | Officiële Microsoft-module, vaste interface (`Get-Secret`/`Set-Secret`), vault later vervangbaar |

| Getest | Resultaat |
|---|---|
| `Set-LFHostCredential -HostName LF-HV01` | Credential opgeslagen in vault `LabForge` als `LabForge-Host-LF-HV01` |
| Ophalen met `Get-LFHostCredential` | PSCredential teruggegeven |
| `Invoke-Command -ComputerName LF-HV01` met die credential | Eerst geweigerd door WinRM; na toevoegen van `LF-HV01` aan `TrustedHosts` → geeft `LF-HV01` terug |

**Weerhouden:** SecretManagement met SecretStore-vault, secretnaam `LabForge-Host-<hostnaam>`.
**Waarom:** geen credentials in code of Git, en LabForge vindt de credential terug op basis van de hostnaam uit de config.

**Problemen onderweg:**
- `TrustedHosts` bevatte enkel het Tailscale-IP → verbinding op hostnaam geweigerd. Hostnaam moet apart toegevoegd worden (als administrator).
- Gebruikersnaam opslaan als `LF-HV01\Administrator` i.p.v. enkel `Administrator`, zodat duidelijk is welk account bedoeld wordt.

**Bronnen:**
- https://learn.microsoft.com/dotnet/api/system.security.cryptography.randomnumbergenerator.getint32
- https://learn.microsoft.com/powershell/utility-modules/secretmanagement/overview