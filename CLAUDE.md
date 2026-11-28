# LabForge — Development Rules

LabForge deploys identical lab environments (Hyper-V VMs) per student, gives the teacher a per-student access list, automatically checks and scores the labs, and cleans everything up after class. Built fully in PowerShell, with a Pode.Web GUI on top.

## Architecture & Constraints

- Structure: `LabForge.psd1` (manifest) + `LabForge.psm1` (loader). Export only via `Export-ModuleMember`.
- Layout:
  - `Public/` — exported functions (one function per file, filename = function name)
  - `Private/` — internal helpers (e.g. `Write-LFLog.ps1`)
  - `Providers/HyperV/` — Hyper-V provider (`Providers/Proxmox/` later)
  - `GUI/` — Pode.Web front-end (calls Public functions only, no business logic)
  - `Config/` — configuration. Only `LabForge.config.example.psd1` is committed; the real config stays local and out of Git.
  - `Schemas/` — JSON schemas for validating lab definitions
  - `Templates/` — lab templates
  - `Tests/` — Pester 5 (`LabForge.Tests.ps1`)
  - `docs/` — `design.md` (design decisions) + `img/`. Read `docs/design.md` before architectural changes.
  - `logs/` — runtime log files (`LabForge_yyyyMMdd.log`). Never commit; never edit by hand.
  - `manifests/`, `sessions/`, `*.manifest.json` — generated lab manifests and session data (git-ignored). Never commit; never hard-code their contents.
- Git-ignored files: respect `.gitignore`. Never force-add (`git add -f`) ignored files. Secrets go in ignored files only (`*.secret*`, `*.key`, `*.pfx`, `*.cred.xml`, `.env`); store credentials with `Export-Clixml` (`*.cred.xml`), never in code or the committed example config.
  - `poc/` — proofs of concept (`01-json-schema`, `02-parallel`, `03-vmgroup`, `04-gui`). Reference only: never import or dot-source poc code in the module. Port ideas into `Public/`/`Private/`/`Providers/` cleanly instead. Do not modify `poc/` unless asked.
- Provider design: all platform-specific code lives in `Providers/<Name>/`. Public functions talk to a provider through one shared contract (same function names and output types per provider). Adding Proxmox must not require changes outside `Providers/Proxmox/`.
- Resource marking: every resource LabForge creates is marked in the Hyper-V VM Notes field (LabForge marker + lab/student identifiers). Cleanup and checks may ONLY touch resources that carry this marker. Never delete or modify unmarked VMs, switches or disks.
- Scale: design for 100–1000 VMs. No per-item prompts, no interactive input in Public functions; use batching and `-Parallel` where it makes sense.
- Output: functions return objects only. NEVER emit formatted output.
- Logging: use the existing `Write-LFLog` (Private) for file logging, plus `Write-Verbose` / `Write-Debug` / `Write-Information`. Do not create a second logging function. `Write-Host` only for UX banners.
- Errors: fail fast (`$ErrorActionPreference = 'Stop'`). Use `$PSCmdlet.ThrowTerminatingError()` for fatal errors.
- Destructive actions (remove VM, cleanup, reset): `[CmdletBinding(SupportsShouldProcess)]` with `-WhatIf` / `-Confirm` support.
- Portability: `#Requires -Version 7.5`. Avoid hard-coded paths; use `$PSScriptRoot` and `Join-Path`. No secrets in plain text (no passwords in code, config or Git).
- Public API stability: do not change exported function names or mandatory parameters.

## Platform

- The Hyper-V provider is Windows-only by nature. Keep Hyper-V cmdlets strictly inside `Providers/HyperV/`.
- Everything outside `Providers/` (core, scoring, GUI, tests with mocks) must stay platform-independent: no Win-specific `$env:` variables (use `[Environment]::UserName` / `MachineName`), no registry, no WMI/CIM.
- Wrap OS-specific code in `if ($IsWindows)` / `if ($IsLinux)` / `if ($IsMacOS)`.
- Files: UTF-8 (no BOM), LF line endings. Treat filenames as case-sensitive.

## Coding Style

- Strict, idiomatic PowerShell: `[CmdletBinding()]`, advanced functions only, strongly typed, no aliases.
- Comment-Based Help directly above the `function` keyword (max. one blank line). Required: `.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER`, `.OUTPUTS`, at least one `.EXAMPLE`.
- Splatting when a call uses more than 3 parameters.
- Hashtable literals: one key-value pair per line (also nested).
- NEVER use backticks (`` ` ``) for line continuation. Use splatting or natural line breaks.
- PascalCase for functions, variables and types (except `$i`, `$j`, `$_`).
- Prefer expandable strings (`"Lab $LabName"`) over concatenation or `-f`.
- Prefer `switch` over long `if/elseif/else` chains.
- Large loops: `foreach ($Item in $Collection)` over `ForEach-Object`, except with `-Parallel`.

## Function Naming

Pattern: `<ApprovedVerb>-LF<Noun>` (approved verbs only, see `Get-Verb`), like the existing `Get-LFVersion` and `Write-LFLog`. Names describe purpose, not implementation. Filename = function name.

- Labs: `New-LFLab`, `Get-LFLab`, `Remove-LFLab`
- Deployment: `Invoke-LFDeployment`
- Access list: `Get-LFAccessList`, `Export-LFAccessList`
- Checks & scoring: `Invoke-LFCheck`, `Get-LFScoreSummary`
- Cleanup: `Invoke-LFCleanup`
- Logging: `Write-LFLog` (exists)

## Type Naming (PSTypeName)

All custom objects use the `LabForge.<Purpose>` prefix:

```
LabForge.LabDefinition   # Lab template: VM specs, network, checks
LabForge.LabInstance     # Deployed lab for one student: VMs, access info, marker
LabForge.CheckResult     # One check outcome: pass/fail, expected vs. actual
LabForge.ScoreSummary    # Score per student: total, per-check results, timestamp
```

## Data Flow

```
LabDefinition → Deploy  → LabInstance (per student, marked in Notes)
                   ↓
                Checks  → CheckResult (per check)
                   ↓
                Scoring → ScoreSummary (per student)
                   ↓
                Cleanup → removes only marked resources
```

Use this flow consistently in Public functions and the GUI.

## Git & Workflow

- GitHub Flow: feature branches with prefixes (`feat/`, `fix/`, `refactor/`, `test/`, `docs/`); keep `main` working.
- Micro-commits: one commit per functional change, independently understandable and revertable.
- Conventional Commits (`feat:`, `fix:`, `refactor:`, `test:`, `docs:`, `chore:`).
- Do NOT push or merge to `main` without asking me first.
- Do NOT change the Trello board ("LabForge – Development"). If something should change there, ask me.

## AI Collaboration Heuristics

- Surgical modification: touch only the requested lines; do not "improve" adjacent code.
- Anti-bloat: simple, procedural fixes over complex abstractions; no future-proofing (except the provider contract above).
- Deduplication: search the codebase first; reuse existing helpers.
- TDD: add/update Pester tests when behavior changes. Mock Hyper-V cmdlets in tests; tests must never create or remove real VMs.
- Running tests: `Invoke-Pester -Path ./Tests -Output Detailed`. When working on one item, run only that part with `-FullNameFilter '<name>'` (or `-TagFilter`).
- Never run commands against real Hyper-V hosts (create/remove VMs, switches, disks) without asking me first.
- Terminal output discipline: never run commands with unbounded output. Pipe through `Select-Object -First` or redirect to a file.