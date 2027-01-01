# AI-gebruik

Bij LabForge gebruik ik **Claude** (Anthropic) via de **chat**. AI helpt, maar ik beslis, controleer, test en commit zelf.

## Waarom geen Claude Code

In de repo staat een `CLAUDE.md` met de regels voor dit project, maar ik heb **Claude Code bewust niet gebruikt**. Een AI-agent die zelf code schrijft, uitvoert en commit, maakt het moeilijk om te bepalen waar de grens met vibe coding ligt, en dat mag niet voor deze opdracht. Via de chat blijf ik zelf verantwoordelijk voor elke regel code die in de repo komt.

## Werkwijze

| Taak | Hoe |
|---|---|
| Code | Per Trello-kaart of feature stel ik de vraag in de chat. Claude geeft voorbeeldcode; ik lees die na, test ze en pas ze waar nodig aan voor ik commit (via GitHub Desktop, kleine commits per onderdeel). |
| Tests | Pester-tests bij elke wijziging (Hyper-V gemockt), daarna testen op de echte host LF-HV01. |
| Fouten zoeken | Foutmeldingen van de host/VM's in de chat plakken en stap voor stap diagnosecommando's uitvoeren. |
| Documentatie | Ik geef de inhoud (wat ik deed, testresultaten, keuzes); Claude schrijft het uit zoals ik het wil. Ik lees na en pas aan. |
| Planning | Trello-kaarten voorstellen en bijwerken, enkel na mijn akkoord. |

## Afspraken: `CLAUDE.md`

`CLAUDE.md` legt de regels van het project vast:

- **Architectuur:** `Public/` – `Private/` – `Providers/`, één functie per bestand, provider-contract, enkel resources met de LabForge-markering aanraken.
- **Stijl:** approved verbs, prefix `LF`, comment-based help, geen backticks, objecten teruggeven.
- **Werkwijze:** feature-/docs-branches, Conventional Commits, tests bij elke wijziging.
- **Grenzen:** niets naar `main` pushen en niets op een echte Hyper-V-host uitvoeren zonder mijn akkoord.

## Controle: AI is niet altijd juist

Alles wordt getest: Pester lokaal, daarna echt op LF-HV01. Enkele keren dat een voorstel van AI niet klopte en de test het aantoonde:

| Voorstel van AI | Wat de test toonde |
|---|---|
| Pre-check rekent enkel `memoryMB` per VM | Schaaltest: 10 studenten goedgekeurd, maar maar 9 pasten → overhead en reserve toegevoegd |
| Ubuntu/Kali-images zonder aanpassing op DHCP | VM kreeg niet het gereserveerde IP (client-id = DUID) → `dhcp-identifier: mac` |
| Kali prebuilt-image werkt meteen met RDP | xrdp luisterde op vsock → `port=3389` in `xrdp.ini` |
| `lab-srv` ziet de gateway als bron-IP bij SSH | Journal toonde het echte IP van de student |

## Bronvermelding

- Claude (Anthropic), Claude-chat, gebruikt november 2026 – januari 2027 voor voorbeeldcode, debugging en het uitschrijven van documentatie bij LabForge.