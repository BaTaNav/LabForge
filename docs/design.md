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

---

## 2026-12-03 — Geïsoleerd netwerk per student

### Probleem
- WinNAT laat maar **één NAT-netwerk per host** toe.
- Port forwarding (`Add-NetNatStaticMapping`) verwijst naar een intern IP; elke externe poort kan maar naar één intern endpoint.
- Alle klonen van de basis-image hadden hetzelfde vaste IP (192.168.250.10) → NAT kan de studenten niet onderscheiden. Een aparte switch per student lost botsingen tussen VM's op, maar niet de toegang van buitenaf.

→ Elke student-VM heeft een **uniek IP** nodig.

### Overwogen
| Optie | Voordeel | Nadeel |
|---|---|---|
| A. DHCP-rol op de host, reservatie per machine (MAC → IP) | Standaard-cmdlets, uitlegbaar, images blijven standaard (enkel DHCP), voorspelbaar IP | Host moet Windows Server met DHCP-rol zijn |
| B. IP doorgeven via Hyper-V KVP + opstartscript in de image | Werkt ook op Windows 11 | Meer code (WMI), elke image heeft een LabForge-specifiek script nodig |

**Weerhouden:** optie A.
**Waarom:** minder en eenvoudigere code, elke image hoeft enkel op DHCP te staan, en het IP van elke student ligt vast (nodig voor port forwarding en toegangsfiches). Optie B kan later als uitbreiding.

### Ontwerp
Per student:
1. Eén gedeelde NAT `LabForge` voor `172.30.0.0/16` (wordt aangemaakt als ze nog niet bestaat).
2. Eerste vrije /24 binnen die prefix (`172.30.<n>.0/24`).
3. Internal vSwitch `LF-<sessie>-<student>-net` met Notes `LabForge;session=<id>;student=<id>`, host-vNIC krijgt `172.30.<n>.1` (gateway).
4. DHCP-scope per student; per machine een reservatie met vaste MAC (`00-15-5D-4C-<n>-<octet>`) → vast IP (`.10`, `.11`, ...).
5. Per templatepoort een NAT-mapping: unieke externe poort → IP:poort van de VM.

Een **mutex** op de host (`Global\LabForgeNetwork`) voorkomt dat parallel uitgerolde studenten hetzelfde subnet kiezen. Bij een fout ruimt de functie op wat ze al aanmaakte.

### Getest
| Test | Resultaat |
|---|---|
| `New-LFHyperVStudentNetwork` voor sessie TEST1, student01, template `alpine-test` | Switch `LF-TEST1-student01-net`, subnet `172.30.1.0/24`, mapping 40000 → 172.30.1.10:22 |
| Test-VM (differencing disk op `alpine-base.vhdx`) met vaste MAC `00155D4C010A` | Kreeg via DHCP exact `172.30.1.10` |
| `Test-NetConnection LF-HV01 -Port 40000` vanaf de client (via Tailscale) | `TcpTestSucceeded : True` |
| `ssh -p 40000 root@LF-HV01` vanaf de client | Ingelogd in de student-VM (`alpine-base:~#`) |
| Pester: naamconventie, Notes, poortkoppeling, host-octetten, -WhatIf | Geslaagd |

### Problemen onderweg
- De oude PoC-NAT (`LF-Build-NAT`, 192.168.250.0/24) moest weg: WinNAT laat maar één NAT toe.
- De basis-image opnieuw gemaakt: tijdens de installatie een vast IP (internet via de build-NAT), op het einde naar DHCP gezet, met `openssh` en `hvtools`.
- Een VM-aanmaakblok werd twee keer uitgevoerd → twee VM's met dezelfde naam; de tweede kon de schijf niet openen ("Access is denied"). Bevestigt de eerdere vaststelling: werken op VM-object/VMId, niet op naam.
- Commando's in de Linux-console plakken via "Type clipboard text" is onbetrouwbaar met een azerty-toetsenbord → SSH vanaf de host gebruikt.

### Op te volgen
- Alle klonen delen dezelfde SSH-hostkey (zit in de basis-image). Per student nieuwe sleutels genereren bekijken bij de kaart "VM's aanmaken uit template".

**Bronnen:**
- https://learn.microsoft.com/virtualization/hyper-v-on-windows/user-guide/setup-nat-network
- https://techcommunity.microsoft.com/blog/virtualization/windows-nat-winnat----capabilities-and-limitations/382303

---

## 2026-12-03 — VM's aanmaken uit template

### Ontwerp
Per student (`New-LFHyperVStudentLab`):
1. Netwerk via `New-LFHyperVStudentNetwork` (zie vorige sectie).
2. Per machine een differencing disk in `<SessionRoot>\<sessie>\<student>\<machine>.vhdx` met de basis-image als parent.
3. VM `LF-<sessie>-<student>-<machine>`: Gen 2, CPU/RAM uit de template (statisch geheugen), automatische checkpoints uit, Secure Boot uit, Notes `LabForge;session=<id>;student=<id>`, vaste MAC (→ gereserveerd IP via DHCP).
4. Starten en wachten tot de VM `Running` is én het verwachte IP rapporteert (hvtools/KVP), met timeout.
5. Wachtwoord van de student + nieuwe SSH-hostkeys (`Initialize-LFHyperVGuest`).

Vóór aanmaak wordt gecontroleerd of de VM-naam al bestaat (Hyper-V laat dubbele namen toe).

### Wachtwoord en hostkeys in de Linux-VM
PowerShell Direct werkt enkel voor Windows-gasten; LabForge moet dus op een andere manier in de VM.

| Optie | Voordeel | Nadeel |
|---|---|---|
| A. Beheer-SSH-sleutel: publieke sleutel in de basis-image, host logt in via het interne IP | Standaard-SSH, werkt voor elke Linux-image (ook Kali), makkelijk te debuggen | Private sleutel op de host moet beveiligd zijn; image heeft `authorized_keys` nodig |
| B. KVP + opstartscript in de image | Geen netwerk nodig | Eigen script per image; wachtwoord leesbaar in KVP |

**Weerhouden:** optie A.
**Waarom:** standaardtools en uitlegbaar, zelfde redenering als bij het netwerk.

**Uitwerking:**
- Sleutel `C:\LabForge\Keys\labforge_ed25519` op de host; map enkel toegankelijk voor Administrators en SYSTEM (`icacls /inheritance:r`).
- Wachtwoord gaat via stdin naar `chpasswd` (niet als argument, dus niet zichtbaar in de proceslijst). Windows voegt `\r` toe aan stdin → met `tr -d '\r'` verwijderd.
- Hostkeys: `rm /etc/ssh/ssh_host_*` + `ssh-keygen -A`, sshd op de achtergrond herstarten (OpenRC of systemd), zodat de beheersessie netjes afsluit.
- Wachtwoord blijft een SecureString tot op de host (versleuteld over remoting).

### Getest
| Test | Resultaat |
|---|---|
| `New-LFHyperVStudentLab` sessie TEST2, template `alpine-test` | VM `LF-TEST2-student01-alpine` Running, IP 172.30.1.10, `ssh -p 40000` OK |
| `New-LFHyperVStudentLab` sessie TEST3 met wachtwoord van `New-LFPassword` | Status OK, GuestReady True, inloggen met het nieuwe wachtwoord |
| SSH-vingerafdruk TEST1 vs TEST3 (zelfde basis-image) | `SHA256:d9p4…` vs `SHA256:UeKc…` → hostkeys per VM vernieuwd |
| Opruimen op basis van Notes | VM, schijven en netwerk verwijderd |
| Pester: naamconventie, CPU/RAM/image, IP/MAC, Notes, enkel VM's met IP initialiseren, Warning bij fout, -WhatIf | Geslaagd |

### Problemen onderweg
- `Set-DhcpServerv4Binding` faalde soms: het gateway-IP op de nieuwe host-vNIC stond nog op *Tentative*. Opgelost door te wachten tot `AddressState` = `Preferred` en de binding enkele keren te proberen.
- Remoting voegt `PSComputerName`/`RunspaceId` toe aan resultaten → met `Select-Object` weggefilterd.

### Bekende beperkingen
- Secure Boot staat uit en Generation 2 is vast; beide zouden later een templateveld kunnen worden.
- Enkel Linux-gasten (SSH). Windows-images zouden PowerShell Direct nodig hebben.
- Half aangemaakte resources bij een fout → kaart "Rollback van half aangemaakte resources".
- Verschillende waarden staan nog als parameterstandaard (NAT-prefix, DNS, pad beheersleutel); verplaatsen naar de config vraagt een schema-aanpassing.

---

## 2026-12-04 — Parallelle uitrol per student

### Ontwerp
- `Invoke-LFParallelDeployment` (core): bereidt per student de poorten en een wachtwoord (`New-LFPassword`, als SecureString) voor, en rolt daarna parallel uit met `ForEach-Object -Parallel -ThrottleLimit` (waarde uit de config).
- `Invoke-LFStudentDeployment` (core): rolt één student uit via `Invoke-LFProvider -Operation New`, met `try/catch` → geeft altijd een resultaat (OK / Warning / Error + reden), nooit een exception.
- Elke runspace laadt de module zelf (`Import-Module`), omdat runspaces de functies van de aanroeper niet kennen.
- Resultaten worden achteraf gesorteerd in de volgorde van de klaslijst en **sequentieel** gelogd (geen gelijktijdige schrijfacties naar hetzelfde logbestand).
- De core blijft provider-onafhankelijk: hij kent enkel `Status` en `Reason` uit het resultaat van de provider.

**Verschil met PoC 2:** in de PoC liep `-Parallel` op de host binnen `Invoke-Command`. Nu loopt de parallelle lus op de client en maakt elke student zijn eigen remoting-verbindingen. Zo werkt dezelfde core voor elke provider, en speelt het `$using:`-probleem uit de PoC niet.

### Getest
| Test | Resultaat |
|---|---|
| 3 studenten, `alpine-test`, ThrottleLimit 5; switch van student02 vooraf aangemaakt | student01 OK (32,4 s), student02 **Error** "Switch 'LF-PAR1-student02-net' bestaat al.", student03 OK (37,1 s) |
| Totale duur vs. som per student | 37,8 s vs. 81,4 s → studenten liepen parallel |
| Vooraf aangemaakte switch van student02 na de fout | Bleef bestaan (opruimlogica verwijdert enkel wat ze zelf aanmaakte) |
| Pester: OK / Warning / Error per student, fout opgevangen, ontbrekende poorten, -WhatIf | Geslaagd |

### Vaststellingen
- Pester-mocks werken niet in andere runspaces → de logica per student zit in een aparte functie (testbaar met mocks); de parallelle lus zelf is getest op de echte host.
- Het netwerk wordt per host geserialiseerd (mutex), de VM-aanmaak en het wachten lopen wel parallel.

---

## 2026-12-14 — Rollback van half aangemaakte resources

### Principe
Enkel opruimen wat **deze uitrol zelf** heeft aangemaakt, nooit op basis van naam of Notes alleen. Reden: bij de parallelle test bestond de switch van student02 al; een rollback op Notes zou die bestaande resources ook verwijderen.

### Ontwerp
| Laag | Wat wordt bijgehouden | Rollback |
|---|---|---|
| Netwerk (`New-LFHyperVStudentNetwork`) | Vlaggen: switch / scope aangemaakt, subnet | Eigen mappings, scope en switch verwijderen |
| VM's op de host (scriptblock in `New-LFHyperVStudentLab`) | VMId per aangemaakte VM, pad per schijf, of de studentmap nieuw was | VM's op **VMId** stoppen en verwijderen, schijven en (nieuwe) studentmap verwijderen |
| Client (`New-LFHyperVStudentLab`) | Of het netwerk door deze aanroep werd aangemaakt | `Remove-LFHyperVStudentNetwork`, daarna fout "mislukt (opgeruimd)" |

- Faalt enkel het zetten van het wachtwoord, dan is er **geen** rollback: de VM werkt, status wordt Warning en de leerkracht beslist.
- Lukt de rollback zelf niet, dan staat dat in de foutmelding ("rollback netwerk mislukt: ...").
- Extra check vóór `New-VHD`: bestaat de basis-image? → duidelijke foutmelding.

### Getest
| Test | Resultaat |
|---|---|
| Template met 2 machines, tweede met ongeldig image-pad (`bestaat-niet.vhdx`), sessie RB1 | Fout: "Uitrol van student01 mislukt (opgeruimd): Basis-image '...bestaat-niet.vhdx' niet gevonden." |
| Controle op de host na de fout | 0 VM's, 0 switches, 0 DHCP-scopes, 0 NAT-mappings, studentmap verwijderd |
| Parallelle test (vorige kaart): switch van student02 bestond al | Bestaande switch bleef staan, andere studenten OK |
| Pester: netwerk opruimen bij falende VM-aanmaak, niets opruimen wat niet zelf aangemaakt is | Geslaagd |

### Op te volgen
- De lege sessiemap blijft staan na een rollback (kan nog andere studenten bevatten) → opruimen in `Remove-LFLabSession`.


---

## 2026-12-14 — Sessiemanifest

### Doel
Bijhouden welke resources bij een sessie horen, zodat opruimen en crash-herstel niet enkel van Notes en namen afhangen (laag 3 van de markering: naam → Notes → manifest).

### Overwogen
| Optie | Voordeel | Nadeel |
|---|---|---|
| Eén JSON-bestand per sessie | Alles op één plaats | Parallelle studenten schrijven tegelijk → wijzigingen overschrijven elkaar; vereist locking |
| Sessiebestand + één bestand per student | Geen schrijfconflicten: elke student schrijft enkel zijn eigen bestand | Lezen = meerdere bestanden combineren |

**Weerhouden:** sessiebestand + één bestand per student.

### Structuur op de host
```
<SessionRoot>\<sessie>\
├── session.json              SessionId, Template, Provider, HostName, Students, Status, CreatedAt, UpdatedAt
└── _manifest\<student>.json  SessionId, StudentId, Status, Resources[] (Type, Name, Id, Status, UpdatedAt)
```

- Sessiestatus: Deploying → Deployed / PartiallyDeployed / Failed.
- Studentstatus: Deploying → Deployed / DeployedWithWarnings / RolledBack.
- Resourcestatus: **Planned → Created → Removed**.
- Wachtwoorden komen **nooit** in het manifest.
- Atomair schrijven: eerst `.tmp`, dan hernoemen → geen half bestand bij een crash.

### Werking per student
1. **Vóór aanmaak:** alle resources als `Planned` (switch, DHCP-scope, NAT-mappings, VM's, schijven); hun namen liggen vooraf vast. Heeft de student al een actief labo in deze sessie → stoppen, niets aanmaken.
2. Na het netwerk: switch, scope (Id = subnet) en mappings (Id = intern IP:poort) → `Created`.
3. Na de VM's: VM's (Id = VMId) en schijven → `Created`.
4. Bij rollback: alle resources `Removed`, student `RolledBack` (netwerk blijft `Created` als de rollback ervan mislukte).
5. Eindstatus `Deployed` of `DeployedWithWarnings`.

### Getest
| Test | Resultaat |
|---|---|
| 2 studenten uitrollen (sessie MAN1, `alpine-test`) | session.json: Deployed, beide studenten; per student 5 resources `Created` met Id (subnet 172.30.1.0/24 en 172.30.2.0/24, intern IP:poort, VMId) |
| Zelfde sessie opnieuw uitrollen | Beide studenten Error na 0,6 s: "heeft al een labo in sessie 'MAN1' (status Deployed)"; niets aangemaakt of verwijderd |
| Pester (echte bestanden in TestDrive): nieuw manifest, upsert, RequireNew, nieuw manifest na RolledBack, ongeldige status, sessie-update, lezen | Geslaagd |
| Pester (mocks): manifest vóór netwerk, Created met Id, eindstatus, RolledBack bij fout, niets aanmaken als manifest faalt | Geslaagd |

### Problemen onderweg
- Bug gevonden door Pester: `@($Students)` met `$null` geeft een lijst

---

## 2026-12-20 — Start-LFLabSession (hoofdcommando)

### Flow
1. Config, host en template inlezen (`Get-LFTemplate -Name` valideert de template).
2. Klaslijst: `-ClassListPath` (CSV) **of** `-StudentCount` (twee parametersets).
3. Provider bepalen (`Resolve-LFProviderName`) en host-credential uit de vault.
4. Sessie-id mag nog niet bestaan op de host (sessiemanifest) → anders stoppen vóór er iets gebeurt.
5. Pre-checks (`Test-LFHost`); bij een fout stoppen met de lijst van mislukte checks.
6. Poorten toewijzen, **zonder** de poorten die de pre-check als "in gebruik" meldde (`UsedPorts`).
7. `-WhatIf`: hier stoppen.
8. Parallelle uitrol; resultaat per student met naam uit de klaslijst en wachtwoord (SecureString) voor de toegangsfiches.

### Keuzes
- **Pre-check vóór poorttoewijzing:** eerst zien welke poorten op de host in gebruik zijn (andere sessies, andere diensten), dan pas toewijzen → poortconflicten kunnen niet meer voorkomen.
- **Bestaande sessie weigeren in het hoofdcommando:** lost de beperking van het sessiemanifest op (tweede uitrol zette de sessie op `Failed`).
- **`-WhatIf` voert de pre-checks wél uit:** zo ziet de leerkracht vooraf of de uitrol zou lukken.
- Parametervalidatie: `ValidateRange(1, 1000)` op het aantal, `ValidateSet` op het scheidingsteken, `ValidateScript` op het pad, `ValidatePattern` op template- en sessie-id.
- Standaard sessie-id: `S<jjjjMMdd>-<uummss>`.

### Getest
| Test | Resultaat |
|---|---|
| `Get-Help Start-LFLabSession -Full` | Beide parametersets, alle parameters en 3 voorbeelden |
| `-WhatIf` met 2 studenten | Pre-check geslaagd, "What if: Sessie DEMO1 uitrollen…", niets aangemaakt |
| Uitrol sessie DEMO1, 2 studenten, `alpine-test` | Status Deployed, student01 OK (40 s), student02 OK (30 s) |
| Inloggen student01 via poort 40000 met het gegenereerde wachtwoord | Ingelogd in de VM |
| Zelfde sessie-id opnieuw | Geweigerd: "Sessie 'DEMO1' bestaat al op LF-HV01 (status Deployed)" |
| Pester (mocks): flow, bestaande sessie, falende pre-check, gebruikte poorten overslaan, config-waarden, PartiallyDeployed, -WhatIf, validatie | Geslaagd |

### Problemen onderweg
- `-WhatIf` werd doorgegeven aan `Add-Content` in `Write-LFLog` → logregels werden in WhatIf-modus niet geschreven. Opgelost met `-WhatIf:$false` op het schrijven naar het logbestand.
---

## 2026-12-20 — Toegangsfiches (CSV + HTML)

### Ontwerp
`Export-LFAccessList` maakt van het resultaat van `Start-LFLabSession` twee bestanden in `output/`:

| Bestand | Voor wie | Inhoud |
|---|---|---|
| `<sessie>-toegang.csv` | Leerkracht | Eén rij per student per poort: StudentId, naam, status, machine, dienst, adres, poort, login, wachtwoord, commando, opmerking |
| `<sessie>-toegang.html` | Studenten (afdrukken) | Eén fiche per student: naam, machines/diensten, adres:poort, commando, login en wachtwoord |

`Start-LFLabSession` roept `Export-LFAccessList` automatisch aan na de uitrol; een fout bij het schrijven maakt de uitrol niet ongeldig (enkel een warning). Opnieuw maken kan met `$s | Export-LFAccessList -Force`.

### Keuzes
- **CSV met `;` en UTF-8 met BOM:** Excel met Belgische instellingen opent het bestand meteen correct, ook met accenten.
- **Dienstnamen uit de template** (ssh, rdp); kant-en-klaar commando bij poort 22 (`ssh -p …`) en 3389 (`mstsc /v:…`).
- **Adres:** standaard de `ComputerName` van de host; `-Address` voor een adres dat studenten gebruiken (bv. DNS-naam of publiek IP).
- **Studenten met Error:** in de CSV zonder wachtwoord, niet op een fiche; bovenaan de HTML een lijst die niet afgedrukt wordt.
- **Printbaar:** `@media print` met een pagina-einde per fiche.
- **Veiligheid:** namen en wachtwoorden HTML-geëscaped; `output/` staat in `.gitignore` (bestanden bevatten wachtwoorden); bestaande fiches worden enkel overschreven met `-Force`.

### Getest
| Test | Resultaat |
|---|---|
| `Start-LFLabSession` sessie DEMO2, 2 studenten, `alpine-test` | 2/2 OK; fiches automatisch geschreven naar `output/DEMO2-toegang.csv` en `.html` |
| CSV | Per student: dienst ssh, adres LF-HV01, poort 40000/40001, wachtwoord, `ssh -p 4000x root@LF-HV01` |
| Pester: CSV + HTML, rij per poort met dienst/adres/commando, Error zonder wachtwoord en zonder fiche, HTML-escaping, `-Address`, overschrijven enkel met `-Force`, ongeldig sessieobject | Geslaagd |

### Bekende beperkingen
- De login (`root`) is een parameter met standaardwaarde, geen veld in de template.
- `output/` is een standaardmap in de modulemap (zie kaart "Config uitbreiden").
---

## 2026-12-20 — Get-LFLabSession (status)

### Ontwerp
- **Provider** (`Get-LFHyperVLab`): scant de host en geeft elke VM en vSwitch terug waarvan de Notes exact `LabForge;session=<id>;student=<id>` zijn, met sessie, student, status en IPv4-adres. Andere resources worden genegeerd.
- **Core** (`Get-LFLabSession`): legt de scan naast het sessiemanifest.
  - Zonder `-SessionId`: overzicht van alle sessies, ook sessies **zonder manifest** (gevonden via de Notes, bv. na een crash).
  - Met `-SessionId`: status per student.

| Status | Betekenis |
|---|---|
| Running | Alle VM's van de student draaien |
| Stopped | Geen enkele VM draait |
| Partial | Een deel van de VM's draait |
| RolledBack | Uitrol mislukt en opgeruimd (manifest), geen VM's meer |
| Error | Een VM die volgens het manifest bestaat, ontbreekt; of de student heeft geen VM's |

**Waarom manifest + scan:** de scan alleen ziet geen VM die verdwenen is; het manifest alleen ziet niet of een VM draait. Samen tonen ze ook resources die er horen te zijn maar ontbreken.

**De core filtert zelf op sessie:** de core vertrouwt er niet op dat elke provider correct filtert (belangrijk voor toekomstige providers).

### Getest
| Test | Resultaat |
|---|---|
| Sessie DEMO3, 3 studenten, `alpine-test` | Overzicht: DEMO3, Deployed, 3 studenten, 3 VM's, 3 draaiend; detail: alle 3 Running met IP |
| VM student02 gestopt, VM student03 verwijderd | student01 Running, student02 **Stopped**, student03 **Error** "VM ontbreekt: LF-DEMO3-student03-alpine" |
| Pester (mocks): Running/Stopped/Error/RolledBack, IP per VM, sessies zonder manifest, scan met `*`, onbekende sessie | Geslaagd |

### Problemen onderweg
- Onder `Set-StrictMode -Version Latest` geeft `$lijst.Eigenschap` een fout als de lijst leeg is → `ForEach-Object <Eigenschap>` gebruikt.
- Pester-test toonde dat de core VM's van een andere sessie meenam als de provider niet filtert → extra filter in de core.
- Een gestopte VM zonder IP toonde `Off ()`: na remoting is een lege waarde geen echte `$null` meer → eerst naar tekst omzetten.

---

## 2026-12-23 — Remove-LFLabSession (opruimen)

### Ontwerp
1. Sessie zoeken via **manifest én Notes-scan** → ook een sessie zonder manifest (na crash) wordt gevonden.
2. Bevestiging: `ConfirmImpact = 'High'`; `-WhatIf` toont enkel wat zou gebeuren.
3. Manifest → `Removing`.
4. Provider (`Remove-LFHyperVLab`), volgorde: VM's stoppen → verwijderen → schijven → netwerken (switch, DHCP-scope, NAT) → achtergebleven scopes/mappings (herkend aan de markering in de scope-beschrijving).
5. Alles weg → sessiemap (met manifest) en lokale toegangsfiches verwijderd; sessie-id opnieuw bruikbaar. Bleef er iets staan → manifest blijft op `Removing`, schijven van die student blijven staan, opnieuw proberen kan.

**Veiligheid:** enkel exact `^LabForge;session=<id>;student=<id>$` (sessie-id geëscaped). Een VM zonder Notes wordt enkel verwijderd als zijn naam in het manifest van deze sessie staat **én** al zijn schijven in de sessiemap liggen (zie crash-herstel).

### Getest op LF-HV01
| Test | Resultaat |
|---|---|
| Half kapotte sessie DEMO3 (student01 draait, student02 gestopt, VM student03 weg) | Get-LFLabSession: Running / Stopped / Error "VM ontbreekt" |
| `-WhatIf` | "Sessie DEMO3 verwijderen (2 VM's, 3 netwerken, schijven en manifest)"; niets verwijderd |
| Lokvogels: `LF-DEMO3-student01-alpine-kopie` (geen Notes) en `LF-DEMO30-student01-alpine` (Notes van sessie DEMO30) | Beide **bleven staan** |
| Opruimen met bevestiging | 2 VM's, 3 schijfmappen (ook student03), 3 netwerken verwijderd; geen switches, scopes, mappings of sessiemap meer |
| Sessie-id DEMO3 opnieuw gebruikt | Uitrol OK, daarna `-Confirm:$false`: Removed (3 resources), toegangsfiches mee verwijderd |

---

## 2026-12-23 — Crash-herstel

### Analyse: wat kan na een crash blijven hangen?
| Resource | Markering | Teruggevonden via |
|---|---|---|
| Switch | Notes, meteen bij aanmaak | Notes-scan |
| DHCP-scope | Beschrijving, meteen bij aanmaak | Scope-beschrijving |
| NAT-mapping | via subnet van de scope | Scope / switch |
| Schijven | in de sessiemap | Sessiemap |
| VM | Notes pas één regel na `New-VM` | Notes-scan, of **manifest** (naam + schijven in sessiemap) als de crash precies daartussen viel |

Het manifest wordt **vóór** de aanmaak geschreven (`Planned`), dus elke resource die kan bestaan, staat erin.

### Test 1 — Ctrl+C (sessie CRASH1, 3 studenten), vroeg afgebroken
| | Manifest | Op de host |
|---|---|---|
| student01, student02 | alles `Planned` | niets (wachtten op de netwerk-mutex) |
| student03 | alles `Planned` | switch + DHCP-scope + 1 NAT-mapping **bestonden wel** |
| Sessie | `Deploying` | sessiemap aanwezig |

→ Crash viel tussen het aanmaken van het netwerk en de manifest-update. Remove vond het netwerk via de Notes-scan; daarna alles leeg.

![CRASH1](img/crash1.png)

### Test 2 — Venster gesloten (sessie CRASH2, 3 studenten), 2 min gewacht
| Student | Manifest | Op de host |
|---|---|---|
| student01 | alles `Planned` | switch + scope + mapping, geen VM |
| student02 | alles `Created` | VM draait (eindstatus nooit geschreven) |
| student03 | netwerk `Created`, VM `Planned` | VM draait |

→ Na het sluiten van het venster liep de remote opdracht op de host verder; het manifest bleef achter op de werkelijkheid. Remove vond **7 resources** (2 VM's, 2 schijfmappen, 3 netwerken — ook het netwerk van student01 dat volgens het manifest niet bestond); daarna alles leeg.

![CRASH2 status](img/crash2-status.png)
![CRASH2 manifest vs host](img/crash2-manifest-vs-host.png)
![CRASH2 opgeruimd](img/crash2-opgeruimd.png)

### Besluit
- Het manifest alleen is na een crash **niet** betrouwbaar (loopt achter); de Notes-scan alleen ziet geen VM zonder markering. **Samen** vinden ze alles terug.
- De sessie- en studentstatus `Deploying` toont meteen dat een uitrol nooit afgerond werd.
- Het geval "VM zonder Notes" (`Via = Manifest`) kwam in de servertests niet voor (crash moet precies tussen `New-VM` en `Set-VM -Notes` vallen); dit pad is aangetoond met Pester (3 tests: wel verwijderd als naam + schijven kloppen, niet als de schijf elders ligt of de naam niet in het manifest staat).

### Vaststelling
- Een remote opdracht loopt op de host verder als de client wegvalt → na een crash even wachten vóór opruimen, of opruimen herhalen.

---

## 2026-12-24 — GUI: Pode.Web-server opzetten

### Versiekeuze Pode.Web
| Versie | Status | Opmerking |
|---|---|---|
| 0.8.3 | Stabiel (PowerShell Gallery) | Volledige documentatie; `Set-PodeWebHomePage -Layouts` |
| 1.0.0-rc1 | Prerelease | Andere API (`Add-PodeWebPage -HomePage -Content`); kan nog wijzigen |

**Weerhouden:** 0.8.3 (met Pode 2.14.2).
**Waarom:** stabiel en volledig gedocumenteerd; een prerelease kan nog brekende wijzigingen krijgen vóór de demo.

### Ontwerp
- `Start-LFGui` (publiek): controleert of Pode (2.8+) en Pode.Web (0.8.3+) geïnstalleerd zijn (anders fout met installatie-instructie), en start de server met de pagina's uit `GUI/Pages/`.
- **GUI bevat geen logica:** pagina-code draait in Pode-runspaces; daar laadt `Import-PodeModule` de LabForge-module → enkel **publieke** functies beschikbaar. Een Pester-test parseert alle pagina's en controleert dat elke `*-LF*`-aanroep een geëxporteerde functie is.
- **Standaard enkel lokaal:** `-Address localhost`; een ander adres geeft een waarschuwing (geen aanmelding).

### Getest
| Test | Resultaat |
|---|---|
| `Start-LFGui`, http://localhost:8085, knop "Toon versie" | Toast met de LabForge-versie (module-functie vanuit Pode-runspace) |
| Vanaf gsm op hetzelfde netwerk naar `http://<ip-laptop>:8085` | Niet bereikbaar |
| Pester: start op localhost:8085, fout bij ontbrekende/te oude Pode(.Web), waarschuwing bij ander adres, poort < 1024 geweigerd, pagina's enkel publieke functies | Geslaagd |

### Problemen onderweg
- `Install-Module Pode.Web` gaf 0.8.3; 1.0 is enkel prerelease → code aangepast naar 0.8.3.
- `Use-PodeWebTemplates`: "Cannot bind argument to parameter 'Path' because it is null". Oorzaak: `Import-Module` vanuit een module laadt Pode.Web **genest** in LabForge; Pode.Web vindt zijn eigen map dan niet via `Get-Module`. Opgelost met `Import-Module -Global`.

---

## 2026-12-24 — GUI: pagina Uitrollen

### Flow
1. Formulier: template, host, aantal studenten **of** klaslijst (CSV-upload), scheidingsteken, sessie-id (optioneel).
2. **Pre-checks uitvoeren** → `Test-LFHost`; resultaat in een tabel.
3. **Uitrollen** → enkel na geslaagde pre-checks; start `Start-LFLabSession` als **Pode-task** op de achtergrond.
4. Tabel met alle uitrollen (Bezig / Deployed / PartiallyDeployed / Fout), ververst automatisch.

### Keuzes
| Probleem | Keuze | Waarom |
|---|---|---|
| De vault vraagt een wachtwoord; Pode-runspaces hebben geen console | `Start-LFGui` haalt de host-credentials **één keer bij de start** op (in de console) en bewaart ze in Pode-state | Enkel in het geheugen, nooit op schijf; geen wachtwoord in de GUI nodig |
| Een uitrol duurt minuten; een webaanvraag kan time-outen | Uitrol als **Pode-task** op de achtergrond, status via state + tabel | Knop antwoordt meteen; pagina blijft bruikbaar |
| Pre-checks in de GUI vs. in `Start-LFLabSession` | Beide | GUI toont ze vooraf aan de leerkracht; `Start-LFLabSession` controleert opnieuw vlak vóór de uitrol |
| Na een uitrol | Pre-checks moeten opnieuw | Een volgende uitrol start nooit op basis van oude pre-checks |

GUI-pagina's gebruiken enkel publieke functies (`Get-LFTemplate`, `Import-LFClassList`, `Test-LFHost`, `Start-LFLabSession`); de Pester-test op de pagina's bewaakt dat.

### Getest
| Test | Resultaat |
|---|---|
| Pre-checks `ethical-hacking`, 1 student | Images en Geheugen Error; Uitrollen geweigerd |
| Pre-checks `alpine-test`, 2 studenten, sessie GUI1 | Alle checks OK |
| Uitrollen vanuit de GUI | Tabel: GUI1 Bezig → Deployed (2/2 OK) |
| Controle via CLI (`Get-LFLabSession`) | student01 en student02 Running met IP; daarna `Remove-LFLabSession`: 6 resources verwijderd |
| Pester: credentials enkel voor hosts op afstand, start met waarschuwing zonder credential, pagina's enkel publieke functies | Geslaagd |
![Pre-checks ethical-hacking: Images en Geheugen Error](img/gui-precheck-fout.png)
![Uitrol GUI1: Deployed 2/2 OK](img/gui-uitrollen.png)

---

## 2026-12-25 — GUI: voortgang & status per student

### Wat
- **Voortgang tijdens de uitrol:** per student Wachtend → Bezig → OK/Fout, en een voortgangsbalk per uitrol (`■■■■□□□□□□ 2/5`). Tabellen verversen elke 10 s.
- **Pagina Status:** overzicht van alle sessies op een host, of per student status, machines en IP's (`Get-LFLabSession`).
- **Duidelijke foutmeldingen:** `ConvertTo-LFErrorMessage` maakt van een fout één korte zin; bekende WinRM-fouten krijgen uitleg. De volledige fout gaat naar de console van de GUI (Pode error log), niet naar de browser.

### Keuzes
| Probleem | Keuze | Waarom |
|---|---|---|
| Voortgang zit in parallelle runspaces | Optionele parameter `-ProgressState` (gesynchroniseerde hashtable) op `Start-LFLabSession`; elke runspace vervangt enkel het object van zijn eigen student | Thread-safe, geen extra remoting; de CLI werkt ongewijzigd |
| Tabel leest terwijl runspaces schrijven | Kopie van de voortgang onder lock (`Monitor` op `SyncRoot`) | Geen "collection was modified"-fouten |
| Voortgangsbalk | Tekstbalk in de tabel in plaats van een apart element | Werkt ook met meerdere uitrollen tegelijk |
| Foutmeldingen | Publieke functie `ConvertTo-LFErrorMessage` | Herbruikbaar in alle pagina's en testbaar met Pester; pre-check-meldingen blijven volledig |
| Knoptekst "Submit" | Niet aangepast | Pode.Web 0.8.3 heeft hiervoor geen parameter in de documentatie |

### Getest
| Test | Resultaat |
|---|---|
| Pester (198 tests), o.a. `ConvertTo-LFErrorMessage` en de parameter `ProgressState` | Geslaagd |
| Uitrol GUI2 (3 studenten) vanuit de GUI | Per student Wachtend → Bezig → OK; balk 0/3 → 3/3; Deployed |
| Status zonder sessie-id | Overzicht met GUI2 |
| Status GUI2 | 3 studenten Draait, met IP |
| Status van een onbestaande sessie | Korte foutmelding, geen stacktrace |

![Voortgang tijdens de uitrol](img/gui-voortgang.png)
![Status per student](img/gui-status.png)


---

## 2026-12-31 — GUI: opruimen & toegangsfiches downloaden

### Wat
- **Pagina Opruimen:** in twee stappen. Eerst een sessie controleren (`Get-LFLabSession`) en de lijst tonen van wat verwijderd wordt, daarna pas de knop *Definitief opruimen*. Het opruimen (`Remove-LFLabSession`) draait als Pode-task; de tabel *Opruimacties* toont Bezig → Opgeruimd / Deels opgeruimd / Fout.
- **Toegangsfiches downloaden:** op de pagina Uitrollen, na een uitrol (kolom *Fiches* = Ja), als HTML of CSV.

### Keuzes
| Probleem | Keuze | Waarom |
|---|---|---|
| Bevestiging vóór opruimen | Twee stappen (controleren → lijst → knop), zelfde patroon als pre-checks → Uitrollen | De leerkracht ziet eerst wat verdwijnt; geen extra Pode.Web-elementen nodig |
| `Remove-LFLabSession` heeft `ConfirmImpact High` | In de GUI aangeroepen met `-Confirm:$false` | De bevestiging gebeurt al in de GUI; een runspace kan niets vragen |
| Opruimen duurt lang bij veel VM's | Pode-task, zoals de uitrol | Een webaanvraag mag niet minuten duren |
| Opruimen tijdens een lopende uitrol | Geweigerd met een melding | Anders verwijdert het opruimen resources die nog aangemaakt worden |
| Download van bestanden met wachtwoorden | Eigen route `/toegang/:sessie/:type`; het pad komt uit de GUI-state, nooit uit de URL; enkel `csv` of `html` | Geen path traversal: enkel fiches van uitrollen uit deze GUI zijn downloadbaar |
| Fiches na opruimen | `Remove-LFLabSession` wist de fiches; de GUI zet de download uit | Geen links naar bestanden die niet meer bestaan |

### Bekende beperkingen
- De download werkt enkel voor uitrollen uit dezelfde GUI-sessie. Na een herstart van de GUI staan de fiches nog in `output/`, maar zijn ze niet meer downloadbaar via de GUI. Bewust: wachtwoorden bestaan enkel op het moment van de uitrol.
- Pode laadt alle modules uit de terminalsessie in zijn runspaces. Een kapotte module in het profiel (bij mij Terminal-Icons met een beschadigd instellingenbestand) laat de GUI niet starten ("Web RunspacePool failed to load"). Oplossing: die module verwijderen uit de sessie of herstellen.

### Getest
| Test | Resultaat |
|---|---|
| Pester: GUI-tests, o.a. pagina's enkel publieke functies | Geslaagd (8) |
| Uitrol GUI3 (`alpine-test`, 2 studenten) | Deployed, kolom Fiches = Ja |
| Download HTML en CSV van GUI3 | Beide bestanden ontvangen |
| Opruimen GUI3: controleren → lijst → Definitief opruimen | Status Opgeruimd |
| Download GUI3 na opruimen | Geweigerd |
| Opruimen van een onbestaande sessie | Korte foutmelding, geen stacktrace |


---

## 2027-01-01 — Realistische template: Ethical Hacking H7 (Scanning & Enumeration)

Op vraag van de docent: de realistische template minstens één keer volledig uitrollen.

### Wat
- `ethical-hacking` is nu het labo H7 van het vak Ethical Hacking: **Kali met GUI** (scanstation, RDP + SSH) en **lab-srv** (Ubuntu Server + `lab-srv-setup.sh` van het labo) in een geïsoleerd netwerk per student.
- Nieuw in het template-schema: **`loginUser` per machine**. LabForge zet het wachtwoord voor die gebruiker en zet de login per machine op de toegangsfiche. Zonder `loginUser`: `root` (zoals voorheen, bv. `alpine-test`).
- Bouwstappen voor de images: `docs/images-bouwen.md`.

### Keuzes
| Keuze | Waarom |
|---|---|
| Kali met GUI via xrdp (TCP 3389), login `kali` | Studenten gebruiken in de les ook een Kali met GUI; `mstsc` staat al op de fiche |
| lab-srv: login `student` met sudo | Ubuntu laat root standaard niet met een wachtwoord inloggen via SSH |
| `lab-srv-setup.sh` in het image, script daarna verwijderd | Studenten krijgen meteen een "server van een collega" zonder het script te zien, zoals het labo vraagt |
| Metasploitable 2 weggelaten | Optioneel in het labo, en mag volgens het labo nooit achter NAT |
| Kali 2 GB, lab-srv 1 GB | Past net op LF-HV01 (±3,1 GB per student met overhead) |
| Build-switch `LF-Build` in de LabForge-NAT (172.30.250.0/24) | WinNAT laat maar één NAT toe; LabForge slaat bezette subnetten over |

### Problemen en oplossingen
| Probleem | Oorzaak | Oplossing |
|---|---|---|
| VM kreeg niet het gereserveerde IP | Ubuntu en Kali sturen standaard een DUID als DHCP client-id; de reservatie werkt op MAC | Netplan `dhcp-identifier: mac`, NetworkManager `ipv4.dhcp-client-id mac` |
| EH1: Kali "geen IP" | Vast build-IP was in het image blijven staan | Verbinding terug op DHCP met `nmcli con mod` (zonder ze te activeren) |
| EH1: lab-srv "SSH niet bereikbaar met de beheersleutel" | Root weigerde de sleutel | Sleutel opnieuw geïnstalleerd (`install -o root -m 600`) + `PermitRootLogin prohibit-password`; vóór het afsluiten getest vanaf de host |
| Kali: "read-only file system" | Bestandssysteem na een harde stop alleen-lezen | Herstart; daarna weer `rw` |
| EH2: RDP naar Kali faalde | Prebuilt Hyper-V-image van Kali zet xrdp op vsock (Enhanced Session) | In `xrdp.ini` `port=3389` i.p.v. `port=vsock://-1:3389` |
| SSH-waarschuwing "remote host identification has changed" | Elke VM krijgt nieuwe hostkeys; dezelfde poort werd eerder door een andere VM gebruikt | Verwacht gedrag; oplossen met `ssh-keygen -R "[host]:poort"` (in de handleiding) |

### Getest
| Test | Resultaat |
|---|---|
| Pester: `loginUser` in schema, initialisatie, toegangsfiches (per machine + `-UserName` overschrijft) | Geslaagd |
| EH1 | Warning: Kali geen IP, lab-srv sleutel geweigerd → images aangepast |
| EH2 | OK in 48 s, beide machines `GuestReady` |
| `nmap -sn` vanuit Kali | 3 hosts: gateway, Kali, lab-srv |
| `nmap -sS -p-` naar lab-srv | 22, 80, 139, 445, 18080 open |
| `ss -tulpn` op lab-srv | Zelfde diensten + SNMP (UDP 161) |
| Bron-IP in `journalctl -u ssh` op lab-srv | Echt IP van de student (WinNAT behoudt het bron-IP) → Lab B werkt zoals bedoeld |
| EH3 (na de xrdp-fix in het image) | RDP naar Kali werkt meteen |

### Bekende beperkingen
- De gateway van elk studentnetwerk is de Hyper-V-host zelf en is zichtbaar in scans. De host-firewall op die adapters moet nagekeken worden.
- Ubuntu 26.04 gebruikt; het labo is geschreven voor 24.04. Het setupscript werkt op beide.
- ±3,1 GB RAM per student: op LF-HV01 past 1 student.