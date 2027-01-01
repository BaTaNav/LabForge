# Basis-images bouwen voor `ethical-hacking`

De template `ethical-hacking` (labo H7 Scanning & Enumeration) gebruikt twee basis-images in de `ImageRoot` van de host (bv. `C:\LabForge\Base`):

| Image | Machine | Login (`loginUser`) |
|---|---|---|
| `kali-base.vhdx` | Kali met GUI, RDP en SSH | `kali` |
| `lab-srv-base.vhdx` | Ubuntu Server + `lab-srv-setup.sh` | `student` |

## Vereisten voor elke LabForge-image

1. **Gen 2** opstarten zonder Secure Boot.
2. Netwerk op **DHCP** met de **MAC als client-id** (de DHCP-reservatie van LabForge werkt op MAC).
3. **`hv_kvp_daemon`** draait, zodat Hyper-V het IP ziet.
4. **sshd** start bij het opstarten, met de publieke LabForge-beheersleutel in `/root/.ssh/authorized_keys` en `PermitRootLogin prohibit-password`.
5. Een lege **`/etc/machine-id`**.

De SSH-hostkeys blijven in de image staan: LabForge vernieuwt ze per VM.

## Build-netwerk (op de host)

Bouw op een eigen switch binnen de LabForge-NAT, met een vast IP in de VM. Nooit op een netwerk met andere machines: `lab-srv` is bewust onveilig.

```powershell
New-VMSwitch -Name LF-Build -SwitchType Internal -Notes 'LabForge;role=build'
New-NetIPAddress -InterfaceAlias 'vEthernet (LF-Build)' -IPAddress 172.30.250.1 -PrefixLength 24
```

Build-IP's: lab-srv `172.30.250.10`, Kali `172.30.250.20` (gateway `172.30.250.1`, DNS `1.1.1.1`).

Tips:
- Werk via SSH vanaf de host: de VM-console staat op QWERTY.
- Zet een build-VM altijd af met `poweroff`, nooit hard: anders kan het bestandssysteem alleen-lezen worden.
- Test de beheersleutel **vóór** het afsluiten:
  ```powershell
  ssh -i C:\LabForge\Keys\labforge_ed25519 -o BatchMode=yes root@<build-IP> hostname
  ```

---

## 1. `lab-srv-base.vhdx`

### 1.1 Installatie
- VM: Gen 2, Secure Boot uit, 2 GB RAM, switch `LF-Build`, geen checkpoints.
- Ubuntu Server (labo: 24.04; ook getest met 26.04), netwerk **manueel** `172.30.250.10/24`, gebruiker **`student`**, **Install OpenSSH server** aangevinkt.

### 1.2 Labo en beheersleutel
Vanaf de host:
```powershell
scp C:\Build\lab-srv-setup.sh C:\LabForge\Keys\labforge_ed25519.pub student@172.30.250.10:/home/student/
```
In de VM:
```bash
sudo bash lab-srv-setup.sh
rm lab-srv-setup.sh                     # studenten mogen het script niet zien

sudo apt-get install -y linux-cloud-tools-virtual
sudo systemctl enable hv-kvp-daemon

sudo mkdir -p /root/.ssh
sudo install -o root -g root -m 600 /home/student/labforge_ed25519.pub /root/.ssh/authorized_keys
sudo chmod 700 /root/.ssh
rm /home/student/labforge_ed25519.pub
echo 'PermitRootLogin prohibit-password' | sudo tee /etc/ssh/sshd_config.d/10-labforge.conf
sudo systemctl restart ssh
```
Test de beheersleutel vanaf de host (zie tips).

### 1.3 Netwerk naar DHCP (geldt bij de volgende start)
```bash
sudo touch /etc/cloud/cloud-init.disabled
sudo tee /etc/netplan/50-cloud-init.yaml >/dev/null <<'EOF'
network:
  version: 2
  ethernets:
    eth0:
      dhcp4: true
      dhcp-identifier: mac
EOF
sudo chmod 600 /etc/netplan/50-cloud-init.yaml
```

### 1.4 Opkuisen
```bash
sudo apt-get clean
sudo truncate -s 0 /etc/machine-id
history -c
sudo poweroff
```

---

## 2. `kali-base.vhdx`

### 2.1 Installatie
- Prebuilt **Hyper-V**-image van kali.org, uitgepakt. VM: Gen 2, Secure Boot uit, 2 GB RAM, switch `LF-Build`, geen checkpoints. Login `kali` / `kali`.
- Tijdelijk vast IP:
  ```bash
  CON="Wired connection 1"
  sudo nmcli con mod "$CON" ipv4.method manual ipv4.addresses 172.30.250.20/24 ipv4.gateway 172.30.250.1 ipv4.dns 1.1.1.1
  sudo nmcli con up "$CON"
  sudo systemctl start ssh
  ```

### 2.2 Pakketten, RDP en beheersleutel
Vanaf de host:
```powershell
scp C:\LabForge\Keys\labforge_ed25519.pub kali@172.30.250.20:/home/kali/
```
In de VM (via SSH):
```bash
sudo apt-get update
sudo apt-get install -y xrdp hyperv-daemons nmap ndiff smbclient snmp
sudo adduser xrdp ssl-cert
echo 'startxfce4' > /home/kali/.xsession

# Prebuilt image zet xrdp op vsock (Enhanced Session): LabForge heeft TCP 3389 nodig
sudo sed -i 's|^port=vsock://-1:3389|port=3389|' /etc/xrdp/xrdp.ini
grep '^port=' /etc/xrdp/xrdp.ini | head -n 1        # moet port=3389 tonen
sudo systemctl enable xrdp ssh hv-kvp-daemon

sudo mkdir -p /root/.ssh
sudo install -o root -g root -m 600 /home/kali/labforge_ed25519.pub /root/.ssh/authorized_keys
sudo chmod 700 /root/.ssh
rm /home/kali/labforge_ed25519.pub
echo 'PermitRootLogin prohibit-password' | sudo tee /etc/ssh/sshd_config.d/10-labforge.conf
sudo systemctl restart ssh
```
Test de beheersleutel vanaf de host (zie tips).

### 2.3 Netwerk naar DHCP (zonder te activeren: de SSH-sessie blijft open)
```bash
sudo nmcli con mod "$CON" ipv4.method auto ipv4.addresses "" ipv4.gateway "" ipv4.dns "" ipv4.dhcp-client-id mac
nmcli -g ipv4.method,ipv4.dhcp-client-id con show "$CON"   # auto en mac
```

### 2.4 Opkuisen
```bash
sudo apt-get clean
sudo truncate -s 0 /etc/machine-id
sudo poweroff
```

---

## 3. Images in de ImageRoot zetten (op de host)

```powershell
$srvVhd  = (Get-VMHardDiskDrive -VMName build-lab-srv).Path
$kaliVhd = (Get-VMHardDiskDrive -VMName build-kali).Path

Copy-Item $srvVhd  C:\LabForge\Base\lab-srv-base.vhdx -Force
Copy-Item $kaliVhd C:\LabForge\Base\kali-base.vhdx -Force
Set-ItemProperty C:\LabForge\Base\lab-srv-base.vhdx -Name IsReadOnly -Value $true
Set-ItemProperty C:\LabForge\Base\kali-base.vhdx -Name IsReadOnly -Value $true
Remove-VM build-lab-srv, build-kali -Force
```

Een image vervangen kan enkel als er geen sessies meer op draaien: ruim die eerst op met `Remove-LFLabSession`. Zet vóór het kopiëren `IsReadOnly` op `$false`.

## 4. Voor studenten

Krijgt een student bij SSH "remote host identification has changed", dan gebruikte hij die poort eerder voor een andere VM. Oplossen met:
```powershell
ssh-keygen -R "[LF-HV01]:<poort>"
```