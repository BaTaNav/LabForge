# Servertests Fase 3 (Remove-LFLabSession + crash-herstel)

Uit te voeren op LF-HV01 vóór Fase 4. Vanuit de LabForge-map op de client.

## 0. Voorbereiden

```powershell
Import-Module .\LabForge.psd1 -Force
Invoke-Pester .\Tests -Output Detailed          # alles groen?

$lf   = Get-Module LabForge
$cred = & $lf { Get-LFHostCredential -HostName LF-HV01 }

# Hulpblok: wat staat er nog op de host voor een sessie?
$check = {
    param($Session)
    Invoke-Command -ComputerName LF-HV01 -Credential $cred -ArgumentList $Session -ScriptBlock {
        param($s)
        "VM's:      " + (@(Get-VM | Where-Object Name -like "LF-$s-*" | ForEach-Object Name) -join ', ')
        "Switches:  " + (@(Get-VMSwitch | Where-Object Name -like "LF-$s-*" | ForEach-Object Name) -join ', ')
        "Scopes:    " + (@(Get-DhcpServerv4Scope | Where-Object Name -like "LF-$s-*" | ForEach-Object Name) -join ', ')
        "Mappings:  " + @(Get-NetNatStaticMapping -ErrorAction SilentlyContinue).Count
        "Sessiemap: " + (Test-Path "C:\LabForge\Sessions\$s")
    }
    "Fiches:    " + (Test-Path ".\output\$Session-toegang.*")
}
```

## 1. Remove-LFLabSession op de half kapotte sessie DEMO3

Bestaat DEMO3 niet meer? Maak hem opnieuw (3 studenten), stop de VM van student02 en verwijder die van student03 (zie Get-LFLabSession-test).

**a) Lokvogels aanmaken (mogen NIET verdwijnen):**
```powershell
Invoke-Command -ComputerName LF-HV01 -Credential $cred -ScriptBlock {
    New-VM -Name 'LF-DEMO3-student01-alpine-kopie' -NoVHD -MemoryStartupBytes 256MB | Out-Null
    New-VM -Name 'LF-DEMO30-student01-alpine' -NoVHD -MemoryStartupBytes 256MB | Out-Null
    Set-VM -Name 'LF-DEMO30-student01-alpine' -Notes 'LabForge;session=DEMO30;student=student01'
}
```

**b) Status en -WhatIf:**
```powershell
(Get-LFLabSession -HostName LF-HV01 -SessionId DEMO3).Students | Format-Table StudentId, Status, Machines, Reason -AutoSize
Remove-LFLabSession -HostName LF-HV01 -SessionId DEMO3 -WhatIf
& $check DEMO3       # alles moet er nog staan
```

**c) Echt opruimen (bevestig met Y):**
```powershell
$r = Remove-LFLabSession -HostName LF-HV01 -SessionId DEMO3
$r | Format-List SessionId, Status, Removed
$r.Resources | Format-Table Type, Name, StudentId, Via, Removed, Error -AutoSize
& $check DEMO3
```
Verwacht: Status `Removed`; enkel nog `LF-DEMO3-student01-alpine-kopie` bij VM's; geen switches/scopes; Sessiemap `False`; Fiches `False`.

**d) Lokvogels staan er nog:**
```powershell
Invoke-Command -ComputerName LF-HV01 -Credential $cred -ScriptBlock {
    Get-VM -Name 'LF-DEMO3-student01-alpine-kopie', 'LF-DEMO30-student01-alpine' | Select-Object Name, Notes
}
```

**e) Sessie-id opnieuw bruikbaar:**
```powershell
$s = Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 1 -SessionId DEMO3
$s.Status
Remove-LFLabSession -HostName LF-HV01 -SessionId DEMO3 -Confirm:$false | Format-List Status, Removed
```

**f) Lokvogels opruimen:**
```powershell
Invoke-Command -ComputerName LF-HV01 -Credential $cred -ScriptBlock {
    Remove-VM -Name 'LF-DEMO3-student01-alpine-kopie', 'LF-DEMO30-student01-alpine' -Force
}
```

## 2. Crash-herstel: Ctrl+C

**a) Uitrol starten en halverwege afbreken:**
```powershell
Start-LFLabSession -HostName LF-HV01 -TemplateName alpine-test -StudentCount 3 -SessionId CRASH1
```
Druk op **Ctrl+C** ±10 seconden na "Pre-check LF-HV01: geslaagd".

**b) Wat bleef er achter?**
```powershell
Get-LFLabSession -HostName LF-HV01 | Format-Table -AutoSize
(Get-LFLabSession -HostName LF-HV01 -SessionId CRASH1).Students | Format-Table StudentId, Status, ManifestStatus, Machines, Reason -AutoSize
$m = & $lf { param($cred) Get-LFSessionManifest -HostConfig ((Get-LFConfig).Hosts | Where-Object Name -eq 'LF-HV01') -SessionId CRASH1 -Credential $cred } $cred
$m.Session | Format-List Status, Students
foreach ($st in $m.Students) { "--- $($st.StudentId): $($st.Status)"; $st.Resources | Format-Table Type, Name, Status -AutoSize }
& $check CRASH1
```
Noteer: sessiestatus (verwacht `Deploying`), status per student, welke resources `Planned`/`Created` zijn en wat echt op de host staat.

**c) Opruimen en controleren:**
```powershell
$r = Remove-LFLabSession -HostName LF-HV01 -SessionId CRASH1 -Confirm:$false
$r.Resources | Format-Table Type, Name, StudentId, Via, Removed, Error -AutoSize
& $check CRASH1
```
Verwacht: alles weg. Staat er een VM met `Via = Manifest`, dan was dat een VM zonder markering die via het manifest herkend werd.

## 3. Crash-herstel: proces afsluiten

Herhaal stap 2 met sessie **CRASH2**, maar start de uitrol in een **apart** PowerShell-venster en sluit dat venster (X) halverwege.
Wacht daarna **2 minuten** (opdrachten die al op de host liepen, kunnen nog afronden) en voer 2b en 2c uit met `CRASH2`.

## 4. Documenteren

In `docs/design.md`, sectie "Crash-herstel": per test (Ctrl+C, venster sluiten) wat er achterbleef, of Remove alles vond, en of er VM's via het manifest herkend werden. Screenshots van 2b en 2c.