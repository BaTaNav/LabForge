# Basis-images bouwen voor `ethical-hacking`

De template `ethical-hacking` (labo H7 Scanning & Enumeration) gebruikt twee basis-images in de `ImageRoot` van de host (bv. `C:\LabForge\Base`):

| Image | Machine | Login (`loginUser`) |
|---|---|---|
| `kali-base.vhdx` | Kali met GUI, RDP en SSH | `kali` |
| `lab-srv-base.vhdx` | Ubuntu Server 24.04 + `lab-srv-setup.sh` | `student` |

## Vereisten voor elke LabForge-image

LabForge maakt van elke image differencing disks. Daarom moet elke image:

1. **Gen 2** opstarten zonder Secure Boot (LabForge zet Secure Boot uit).
2. Het netwerk op **DHCP** hebben, met de **MAC als client-id**: de DHCP-reservatie van LabForge werkt op MAC.
3. **`hv_kvp_daemon`** draaien, zodat Hyper-V het IP ziet.
4. **sshd** starten bij het opstarten, met de **publieke LabForge-beheersleutel** in `/root/.ssh/authorized_keys`. Daarmee zet LabForge het wachtwoord van de `loginUser` en nieuwe SSH-hostkeys.
5. Een **lege `/etc/machine-id`** hebben, zodat elke kloon een eigen id krijgt.

De SSH-hostkeys blijven in de image staan: zonder hostkeys start sshd niet, en LabForge vernieuwt ze per VM.

Bouw de images op een build-switch met internet (zoals bij `alpine-base.vhdx`), nooit op een netwerk met andere machines: `lab-srv` is bewust onveilig.

---

## 1. `lab-srv-base.vhdx`

### 1.1 Installatie

- VM: Gen 2, Secure Boot uit, 2 GB RAM tijdens de build (LabForge geeft hem later 1 GB), build-switch.
- Ubuntu Server 24.04, standaardinstallatie:
  - gebruiker **`student`** (tijdelijk wachtwoord, LabForge vervangt het)
  - **Install OpenSSH server** aanvinken

### 1.2 Het labo opzetten

Kopieer `lab-srv-setup.sh` naar de VM (bv. met `scp`) en voer uit:

```bash
sudo bash lab-srv-setup.sh
rm lab-srv-setup.sh          # studenten mogen het script niet zien
```

### 1.3 LabForge-vereisten

```bash
# 3. Hyper-V KVP (IP zichtbaar in Hyper-V)
sudo apt-get install -y linux-cloud-tools-virtual
sudo systemctl enable hv-kvp-daemon

# 4. Beheersleutel voor root (inhoud van labforge_ed25519.pub op de host)
sudo mkdir -p /root/.ssh
echo 'ssh-ed25519 AAAA... labforge' | sudo tee /root/.ssh/authorized_keys
sudo chmod 700 /root/.ssh
sudo chmod 600 /root/.ssh/authorized_keys

# 2. DHCP met MAC als client-id; cloud-init mag het netwerk niet meer aanpassen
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

### 1.4 Opkuisen en afsluiten

```bash
sudo apt-get clean
sudo truncate -s 0 /etc/machine-id
sudo rm -f /var/lib/dbus/machine-id
sudo ln -s /etc/machine-id /var/lib/dbus/machine-id
history -c
sudo poweroff
```

---

## 2. `kali-base.vhdx`

### 2.1 Installatie

- VM: Gen 2, Secure Boot uit, 2 GB RAM, build-switch.
- Kali met de standaard desktop (Xfce), gebruiker **`kali`**. Een prebuilt Hyper-V-image van kali.org of de installer-ISO.

### 2.2 Pakketten en diensten

```bash
sudo apt-get update
sudo apt-get install -y xrdp hyperv-daemons nmap ndiff smbclient snmp

# RDP op TCP 3389 (geen "Hyper-V Enhanced Session" via kali-tweaks: die luistert op vsock)
sudo adduser xrdp ssl-cert
echo 'startxfce4' > ~/.xsession
sudo systemctl enable xrdp ssh hv-kvp-daemon
```

### 2.3 LabForge-vereisten

```bash
# 4. Beheersleutel voor root
sudo mkdir -p /root/.ssh
echo 'ssh-ed25519 AAAA... labforge' | sudo tee /root/.ssh/authorized_keys
sudo chmod 700 /root/.ssh
sudo chmod 600 /root/.ssh/authorized_keys

# 2. DHCP met MAC als client-id (NetworkManager)
sudo tee /etc/NetworkManager/conf.d/labforge.conf >/dev/null <<'EOF'
[connection]
ipv4.dhcp-client-id=mac
EOF
```

### 2.4 Opkuisen en afsluiten

```bash
sudo apt-get clean
sudo truncate -s 0 /etc/machine-id
sudo rm -f /var/lib/dbus/machine-id
sudo ln -s /etc/machine-id /var/lib/dbus/machine-id
history -c
sudo poweroff
```

---

## 3. Images in de ImageRoot zetten (op de host)

```powershell
# VHDX van de build-VM's kopiëren (pad van je build-VM's aanpassen)
Copy-Item 'C:\Build\lab-srv\lab-srv.vhdx' 'C:\LabForge\Base\lab-srv-base.vhdx'
Copy-Item 'C:\Build\kali\kali.vhdx'       'C:\LabForge\Base\kali-base.vhdx'

# Read-only: een parent van differencing disks mag nooit wijzigen
Set-ItemProperty 'C:\LabForge\Base\lab-srv-base.vhdx' -Name IsReadOnly -Value $true
Set-ItemProperty 'C:\LabForge\Base\kali-base.vhdx'    -Name IsReadOnly -Value $true
```

Verwijder daarna de build-VM's (niet de gekopieerde VHDX'en). Start ze ook niet meer op: een parent die verandert, maakt alle differencing disks ongeldig.