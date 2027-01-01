# Schaaltest

Doel: aantonen hoe LabForge schaalt, en doorrekenen naar een volledige klas en meer.
Gemeten met `Tools/Measure-LFScale.ps1` op 31/12/2026.

## Opzet

| | |
|---|---|
| Host | LF-HV01 (Windows Server 2025, Hyper-V) |
| Template | `alpine-test`: 1 VM per student, 1 vCPU, 512 MB RAM, differencing disk op `alpine-base.vhdx` |
| ThrottleLimit | 5 (uit de config) |
| Vrij RAM vóór de test | ±6,2 GB |
| Runs | 1, 5, 10 en 20 studenten, plus het maximum dat in het vrije RAM past (`-IncludeMax`, reserve 2 GB → 8 studenten) |

Per run: pre-checks → vrij RAM en schijf meten → `Start-LFLabSession` → 30 s wachten → opnieuw meten (plus grootte van de sessiemap) → `Remove-LFLabSession`.

## Resultaten

| Studenten | OK | Uitrol totaal | Per student (totaal / aantal) | Gem. duur per student | Max. duur per student | RAM per student | Schijf per student |
|---|---|---|---|---|---|---|---|
| 1 | 1 | 32,0 s | 32,0 s | 26,7 s | 26,7 s | 556 MB | 36 MB |
| 5 | 5 | 78,1 s | 15,6 s | 50,0 s | 72,5 s | 528 MB | 36 MB |
| 8 | 8 | 111,0 s | 13,9 s | 52,1 s | 72,1 s | 546 MB | 36 MB |
| 10 | 9 | 128,1 s | 12,8 s | 53,4 s | 72,6 s | 513 MB | 36 MB |
| 20 | – | overgeslagen | | | | | |

- **20 studenten:** geweigerd door de pre-check `Geheugen` (10 240 MB nodig, 6 491 MB vrij). Er werd niets aangemaakt.
- **10 studenten:** student10 kon niet starten ("Not enough memory in the system to start the virtual machine"). LabForge ruimde enkel die student op en rolde de andere 9 gewoon uit. Het opruimen van de sessie verwijderde daarna 27 resources (9 × 3).
- **Opruimen:** 9,8 s voor 1 student (proefrun). Alle runs eindigden met status `Removed`.

## Wat dit toont

- **Parallel loont:** de tijd per student zakt van 32 s (1 student) naar 12,8 s (10 studenten). Eén student afzonderlijk duurt langer bij meer tegelijk (27 s → ±53 s gemiddeld), omdat 5 uitrollen dezelfde host en schijf delen.
- **RAM is de beperking:** ±530 MB per student voor een VM van 512 MB, dus tot ±40 MB overhead per VM. Schijf is geen probleem: ±36 MB per student na het opstarten, dankzij differencing disks.
- **Robuust bij te weinig resources:** te veel studenten worden vooraf geweigerd. Gaat het tijdens de uitrol toch mis, dan faalt enkel die student, met een duidelijke reden.
- **Verbeterpunt pre-check (opgelost):** de pre-check rekende met enkel 512 MB per VM en keurde 10 studenten goed, terwijl er maar 9 pasten. Hij rekent nu met `memoryMB` + een overhead per VM (`MemoryOverheadMB`, standaard 64 MB) + een reserve voor de host (`MemoryReserveMB`, standaard 1024 MB), beide instelbaar in de config. Met dezelfde cijfers (6 230 MB vrij): 9 studenten → 9 × 576 + 1 024 = 6 208 MB nodig, OK; 10 studenten → 6 784 MB nodig, geweigerd. Dat komt overeen met wat er echt paste.

## Doorrekening

Formules (op basis van de metingen hierboven):

- **RAM** ≈ aantal studenten × 530 MB + reserve voor de host (2 GB)
- **Schijf** ≈ aantal studenten × 36 MB, plus de basisimage één keer
- **Uitroltijd** ≈ aantal studenten × 12,8 s (bij ThrottleLimit 5 op deze host)

| Studenten | RAM nodig | Schijf | Uitroltijd (ThrottleLimit 5) |
|---|---|---|---|
| 20 | ±12,4 GB | ±0,7 GB | ±4,3 min |
| 30 | ±17,5 GB | ±1,1 GB | ±6,4 min |
| 100 | ±53,8 GB | ±3,5 GB | ±21 min |

Voorbehoud:
- Dit geldt voor een lichte Alpine-VM. Een zwaardere template schaalt mee met zijn RAM per student.
- Op een host met meer CPU's en snellere schijven kan de ThrottleLimit hoger, wat de uitroltijd verkort. Op deze host is dat niet gemeten.
- RAM is gemeten als verschil in vrij geheugen voor en na de uitrol. Andere processen op de host beïnvloeden dat licht.
- Schijf is gemeten net na het opstarten. Differencing disks groeien zodra studenten in hun VM werken.
- 100 studenten passen niet op één host zoals LF-HV01. Dan zijn meerdere hosts nodig: aantal hosts ≈ benodigd RAM / bruikbaar RAM per host. Verdelen over meerdere hosts staat bij de extra's.