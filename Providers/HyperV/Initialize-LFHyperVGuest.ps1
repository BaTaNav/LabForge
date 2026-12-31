function Initialize-LFHyperVGuest {
    <#
    .SYNOPSIS
        Zet het wachtwoord van de student en nieuwe SSH-hostkeys in Linux-VM's.
    .DESCRIPTION
        Draait op de Hyper-V-host en logt via SSH met de LabForge-beheersleutel in op het
        interne IP van elke VM. Daar:
        1. wordt het wachtwoord gezet van de loginUser van die machine (standaard root),
        via stdin, niet als argument;
        2. worden de SSH-hostkeys vernieuwd, zodat klonen niet dezelfde sleutel delen.
        Werkt voor Linux-images met OpenRC (Alpine) of systemd (bv. Kali).
    .PARAMETER HostConfig
        Hostobject uit de config.
    .PARAMETER Machines
    Machines met minstens Name en IPAddress, optioneel LoginUser (standaard root).
    .PARAMETER Password
        Wachtwoord van de student.
    .PARAMETER Credential
        Credential voor de host.
    .PARAMETER KeyPath
        Pad naar de private beheersleutel op de host.
    .PARAMETER TimeoutSeconds
        Hoe lang gewacht wordt tot SSH in de VM antwoordt.
    .EXAMPLE
        Initialize-LFHyperVGuest -HostConfig $h -Machines $lab.Machines -Password $pw -Credential $cred
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][pscustomobject]$HostConfig,
        [Parameter(Mandatory)][object[]]$Machines,
        [Parameter(Mandatory)][securestring]$Password,
        [pscredential]$Credential,
        [ValidateNotNullOrEmpty()][string]$KeyPath = 'C:\LabForge\Keys\labforge_ed25519',
        [ValidateRange(5, 300)][int]$TimeoutSeconds = 60
    )

    $plan = @{
        KeyPath        = $KeyPath
        TimeoutSeconds = $TimeoutSeconds
        Password       = $Password   # SecureString blijft versleuteld over remoting
        Machines       = @($Machines | ForEach-Object {
                $loginUser = if ($_.PSObject.Properties['LoginUser'] -and $_.LoginUser) { $_.LoginUser } else { 'root' }
                [pscustomobject]@{ Name = $_.Name; IPAddress = $_.IPAddress; LoginUser = $loginUser }
            })
    }

    Invoke-LFHostCommand -HostConfig $HostConfig -Credential $Credential -ArgumentList $plan -ScriptBlock {
        param($Plan)
        $plain = [System.Net.NetworkCredential]::new('', $Plan.Password).Password

        foreach ($m in $Plan.Machines) {
            $result = [pscustomobject]@{ Name = $m.Name; IPAddress = $m.IPAddress; Success = $false; Error = $null }
            $sshArgs = @(
                '-i', $Plan.KeyPath,
                '-o', 'BatchMode=yes',
                '-o', 'StrictHostKeyChecking=no',
                '-o', 'UserKnownHostsFile=NUL',
                '-o', 'LogLevel=ERROR',
                '-o', 'ConnectTimeout=5',
                "root@$($m.IPAddress)"
            )
            try {
                if (-not (Test-Path -Path $Plan.KeyPath)) {
                    throw "Beheersleutel '$($Plan.KeyPath)' niet gevonden op de host."
                }

                # 1. Wachten tot sshd in de VM antwoordt
                $deadline = (Get-Date).AddSeconds($Plan.TimeoutSeconds)
                do {
                    $null = & ssh.exe @sshArgs 'true' 2>&1
                    $up = $LASTEXITCODE -eq 0
                    if (-not $up) { Start-Sleep -Seconds 3 }
                } until ($up -or (Get-Date) -gt $deadline)
                if (-not $up) { throw 'SSH niet bereikbaar met de beheersleutel.' }

                # 2. Wachtwoord via stdin; tr verwijdert de Windows-regeleinde (\r)
                $out = "$($m.LoginUser):$plain" | & ssh.exe @sshArgs "tr -d '\r' | chpasswd" 2>&1
                if ($LASTEXITCODE -ne 0) { throw "chpasswd mislukt: $out" }

                # 3. Nieuwe hostkeys; sshd herstarten op de achtergrond zodat deze sessie netjes afsluit
                $renew = "rm -f /etc/ssh/ssh_host_* && ssh-keygen -A && " +
                    "( sleep 1; rc-service sshd restart || systemctl restart ssh || systemctl restart sshd ) >/dev/null 2>&1 </dev/null &"
                $out = & ssh.exe @sshArgs $renew 2>&1
                if ($LASTEXITCODE -ne 0) { throw "Hostkeys vernieuwen mislukt: $out" }

                $result.Success = $true
            }
            catch {
                $result.Error = $_.Exception.Message
            }
            $result
        }
    }
}