# Een provider toevoegen

De core (sessies, studenten, poorten, wachtwoorden) weet niets van Hyper-V.
Alles wat platform-specifiek is, zit in een provider onder `Providers/<Naam>/`.

## 1. Map en manifest
`Providers/<Naam>/provider.json` (gevalideerd met `Schemas/provider.schema.json`):

```json
{
  "name": "Proxmox",
  "description": "Proxmox VE via REST API",
  "commands": {
    "Test":   "Test-LFProxmoxHost",
    "New":    "New-LFProxmoxStudentLab",
    "Get":    "Get-LFProxmoxLab",
    "Remove": "Remove-LFProxmoxLab"
  }
}
```

## 2. De 4 functies (één bestand per functie in dezelfde map)
Elke functie moet minstens deze parameters hebben (gecontroleerd door `Get-LFProvider`):

| Operatie | Verplichte parameters | Doel |
|---|---|---|
| Test   | HostConfig, Template, StudentCount, Credential | Pre-checks op de host |
| New    | HostConfig, SessionId, Student, Template, Ports, Password, Credential | Labo van één student aanmaken |
| Get    | HostConfig, SessionId, Credential | Resources van een sessie opzoeken |
| Remove | HostConfig, SessionId, Credential | Resources van een sessie verwijderen |

Elke resource krijgt een markering met sessie en student (Hyper-V: Notes-veld `LabForge;session=<id>;student=<id>`).

## 3. Gebruiken
- Zet `"Provider": "<Naam>"` bij de host in `Config/labforge.config.json`.
- Optioneel: `"provider": "<Naam>"` in een template als die template enkel op dat platform werkt.

## 4. Testen
`Tests/Provider.Tests.ps1` test automatisch elke map in `Providers/` tegen het contract.
Een nieuwe provider is pas klaar als die test slaagt.