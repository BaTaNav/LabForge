---

## Fase 1–3: wat ik leerde tijdens de bouw

### PowerShell

**StrictMode en lege lijsten**
Onder `Set-StrictMode -Version Latest` geeft `$lijst.Eigenschap` (member-access enumeration) een fout als `$lijst` leeg is.
→ Gebruik `$lijst | ForEach-Object Eigenschap`; dat werkt ook voor een lege lijst.
Gevonden in: `Get-LFLabSession` (student zonder VM's).

**`@($null)` is geen lege lijst**
`@($null).Count` is **1**. Een parameter die niet meegegeven werd, gaf zo een lijst met één leeg element en overschreef de studentenlijst in het manifest.
→ Filteren: `@($lijst | Where-Object { $_ })`.
Gevonden door een Pester-test op `Set-LFSessionManifest`.

**`-WhatIf` wordt doorgegeven aan onderliggende cmdlets**
Met `-WhatIf` op `Start-LFLabSession` schreef `Add-Content` in `Write-LFLog` niets weg ("What if: Add Content").
→ Bij acties die altijd moeten gebeuren (logging): `-WhatIf:$false`.

**Variabele gevolgd door `:` in een string**
`"Pre-check $HostName: ..."` wordt gelezen als een variabele met scope (`$HostName:`).
→ `"${HostName}: ..."`.

**Stdin naar een Linux-commando vanuit Windows**
PowerShell op Windows voegt `\r\n` toe als je een string naar een extern programma pipet. Bij `chpasswd` zou het wachtwoord dan een onzichtbare `\r` bevatten.
→ Aan Linux-kant verwijderen: `tr -d '\r' | chpasswd`.

**`Import-Module` vanuit een module laadt genest**
Een module die `Import-Module` aanroept, laadt die module standaard in haar eigen sessiestatus (genest), niet globaal. Code die zichzelf zoekt via `Get-Module` (zoals Pode.Web) vindt zich dan niet.
→ `Import-Module -Global`.

### Remoting

**Remoting voegt eigenschappen toe**
Objecten die via `Invoke-Command` terugkomen, krijgen `PSComputerName` en `RunspaceId`.
→ Wegfilteren met `Select-Object <gewenste eigenschappen>`.

**Lege waarden na remoting**
Een waarde die op de host `$null` was, gedroeg zich na remoting niet altijd als `$null` (een gestopte VM toonde `Off ()`).
→ Eerst naar tekst omzetten: `"$($waarde)".Trim()`.

**SecureString over remoting**
Een SecureString blijft versleuteld als je hem via `-ArgumentList` naar de host stuurt; pas op de host omzetten naar tekst (`[System.Net.NetworkCredential]::new('', $ss).Password`).

**TrustedHosts buiten een domein**
In een werkgroep weigert WinRM de verbinding tot de host in `TrustedHosts` staat. Een naam en een IP-adres zijn aparte items.

### Hyper-V en netwerk

**Hyper-V laat dubbele VM-namen toe**
Een commando twee keer uitvoeren gaf twee VM's met dezelfde naam; de tweede kon de schijf niet openen ("Access is denied"), en `Get-VMDvdDrive -VMName` gaf een lijst terug.
→ Altijd werken met het VM-object of de VMId, en vóór aanmaak controleren of de naam al bestaat.

**WinNAT: maar één NAT per host**
`New-NetNat` werkt maar voor één NAT-netwerk per host.
→ Eén gedeelde NAT (172.30.0.0/16) met een /24 per student.

**Port forwarding vraagt unieke IP's**
Een externe poort kan maar naar één intern IP. Klonen met hetzelfde vaste IP zijn van buitenaf niet te onderscheiden.
→ DHCP-reservatie per VM (vaste MAC → vast IP).

**Nieuw IP-adres staat eerst op *Tentative***
`Set-DhcpServerv4Binding` faalde soms op een net aangemaakte host-vNIC.
→ Wachten tot `AddressState` = `Preferred`, en de binding enkele keren proberen.

**Linux-console in Hyper-V Manager**
"Type clipboard text" typt verkeerde tekens met een azerty-toetsenbord.
→ Via SSH vanaf de host werken.

### Pester

**Mocks werken niet in andere runspaces**
`ForEach-Object -Parallel` draait in aparte runspaces; daar bestaan de mocks niet.
→ De logica per student in een aparte functie (`Invoke-LFStudentDeployment`) die wél met mocks te testen is; de parallelle lus zelf getest op de echte host.

**Echte bestanden testen met TestDrive**
Voor het manifest werkt een mock niet goed (de merge-logica draait in het scriptblock). Met `ComputerName = 'localhost'` en `SessionRoot = $TestDrive` draait de echte code tegen tijdelijke bestanden.

**Volgorde van aanroepen controleren**
`Should -Invoke` controleert niet de volgorde. Met een lijst die in elke mock wordt aangevuld (`$script:calls.Add(...)`), kun je testen dat het manifest vóór het netwerk geschreven wordt.

### Bronnen
- about_Strict_Mode: https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_strict_mode
- about_Member-Access_Enumeration: https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_member-access_enumeration
- Set up a NAT network (Hyper-V): https://learn.microsoft.com/virtualization/hyper-v-on-windows/user-guide/setup-nat-network
- WinNAT capabilities and limitations: https://techcommunity.microsoft.com/blog/virtualization/windows-nat-winnat----capabilities-and-limitations/382303
- Pester – Mocking: https://pester.dev/docs/usage/mocking
- Pester – TestDrive: https://pester.dev/docs/usage/testdrive

---

## 2026-12-25 — GUI: voortgang & status per student

- **`$using:` met een hashtable in `ForEach-Object -Parallel`** ...
- **Nieuwe publieke functie = ook `FunctionsToExport` in de psd1.** ...