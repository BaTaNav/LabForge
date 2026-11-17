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
| `Config/` | Configuratie (`*.example.psd1` in git, echte config niet) |
| `GUI/` | Pode.Web-interface |
| `Tests/` | Pester-tests |
| `docs/` | Documentatie |

## Gebruik

```powershell
Import-Module .\LabForge.psd1 -Force
Get-LFVersion
Invoke-Pester .\Tests
```

## Workflow

- `main` is beschermd: enkel via pull request.
- Werk op `feature/<naam>`, merge via PR.
