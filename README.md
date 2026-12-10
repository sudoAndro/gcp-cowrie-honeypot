# 🍯 GCP Cowrie Honeypot – «srv-backup-zh01»

Ein SSH- und Telnet-Honeypot in der Google Cloud (Region Zürich), der sich als **Backup-Fileserver einer Firma mit 1 TB RAM und 128 CPU-Kernen** ausgibt. Ziel: echte Angriffe aus dem Internet beobachten, auswerten und verstehen.

> **Ergebnis nach rund 25 Stunden:** 6'407 Verbindungen von 144 IP-Adressen, mehrere gefangene Malware-Samples und ein live beobachteter «Botnetz-Krieg».
> → Details in [docs/ergebnisse-24h.md](docs/ergebnisse-24h.md)

---

## Inhalt

- [Warum dieses Projekt?](#warum-dieses-projekt)
- [Architektur](#architektur)
- [Die Fake-Identität](#die-fake-identität)
- [Sicherheitskonzept](#sicherheitskonzept)
- [Aufbau Schritt für Schritt](#aufbau-schritt-für-schritt)
- [Auswertung](#auswertung)
- [Lessons Learned](#lessons-learned)
- [Repo-Struktur](#repo-struktur)
- [Hinweis](#hinweis)

---

## Warum dieses Projekt?

Ich bilde mich zum ICT Supporter SIZ weiter und möchte langfristig in die Cybersecurity. Ein Honeypot ist der direkteste Weg, um zu sehen, **wie Angreifer wirklich vorgehen**, statt nur darüber zu lesen. Dabei habe ich gleichzeitig gelernt:

- Google Cloud: Projekte, IAM, VPC-Firewall, Compute Engine
- Linux-Hardening: SSH auf anderem Port, eigene Dienst-User, systemd
- Log-Analyse mit `jq` und Bash
- Malware-Triage mit VirusTotal und dem **MITRE ATT&CK**-Framework

---

## Architektur

```mermaid
flowchart LR
    I[🌍 Internet<br/>Bots & Angreifer] -->|TCP 22 SSH<br/>TCP 23 Telnet| FW{GCP VPC-Firewall}
    A[👤 Admin<br/>PuTTY + Key] -->|TCP 22222| FW
    FW --> VM

    subgraph VM [VM srv-backup-zh01 · e2-medium · Debian 13 · europe-west6]
        C[Cowrie<br/>User: cowrie<br/>Ports 22/23 via authbind]
        S[echtes sshd<br/>Port 22222<br/>nur Key-Login]
    end

    VM -->|ausgehend nur TCP 80/443| O[Internet]
```

| Komponente | Wert |
|---|---|
| Cloud | Google Cloud (Free Trial) |
| Region | `europe-west6` (Zürich) |
| Maschinentyp | `e2-medium` (2 vCPU, 4 GB RAM), ca. 33 USD/Monat |
| OS | Debian 13 (Trixie) |
| Honeypot | [Cowrie](https://github.com/cowrie/cowrie), installiert per `pip` in einem venv |

---

## Die Fake-Identität

Die Idee: ein Mix aus **Miner-Köder** (viel Rechenleistung) und **Datendieb-Köder** (Firmen-Backupserver).

| Befehl im Honeypot | Echte VM | Was Angreifer sehen |
|---|---|---|
| `hostname` | – | `srv-backup-zh01` |
| `free -h` | 4 GB | **~1 TB RAM** |
| `nproc` | 2 | **128** |
| `cat /proc/cpuinfo` | Intel, 2 Kerne | **2× AMD EPYC 9554 64-Core** |
| `lscpu` | 2 CPUs | **128 CPUs, 2 Sockel, 2 NUMA-Nodes** |

Wichtig ist die **Konsistenz**: Wenn `free` 1 TB zeigt, aber `lscpu` nur 2 Kerne, verrät sich der Honeypot. Deshalb sind alle Befehle aufeinander abgestimmt.

Umgesetzt mit zwei Cowrie-Mechanismen:
- **`contents_path`** → eigene Versionen von `/proc/meminfo` und `/proc/cpuinfo` ([honeyfs/](honeyfs/))
- **`txtcmds`** → eigene Ausgaben für `nproc` und `lscpu` ([txtcmds/](txtcmds/))

Die 128-Kern-`cpuinfo` wird per Skript erzeugt: [scripts/make-cpuinfo.sh](scripts/make-cpuinfo.sh)

---

## Sicherheitskonzept

Ein Honeypot **soll** angegriffen werden. Umso wichtiger ist, dass er nicht selbst zur Waffe wird.

### Firewall (GCP VPC)

| Regel | Richtung | Ports | Zweck |
|---|---|---|---|
| `default-allow-ssh` | eingehend | TCP 22 | Cowrie (SSH) |
| `allow-honeypot-telnet` | eingehend | TCP 23 | Cowrie (Telnet), lockt IoT-Botnetze an |
| `allow-admin-22222` | eingehend | TCP 22222 | echter Admin-Zugang, nur mit Key |
| `default-allow-icmp` | eingehend | ICMP | Ping, Server wirkt «lebendig» |
| ~~`default-allow-rdp`~~ | – | ~~3389~~ | **gelöscht**, unnötig auf Linux |
| `allow-web-egress` | ausgehend | TCP 80, 443 | `apt` und Malware-Downloads von Cowrie |
| `deny-all-egress` | ausgehend | alle | **alles andere blockiert** |

Bei GCP gewinnt die **kleinere Prioritätszahl**: `allow-web-egress` (1000) schlägt `deny-all-egress` (65000).

Gegenprobe nach dem Einrichten:
```bash
getent hosts google.com                                        # DNS geht
sudo apt update                                                # 80/443 gehen
timeout 5 bash -c '</dev/tcp/1.1.1.1/22' && echo OFFEN || echo ZU   # → ZU
```

### Weitere Massnahmen

- **Echtes SSH auf Port 22222**, nur Public-Key-Login (Passwort-Login ist bei GCP-Images aus)
- **Eigener SSH-Key nur für diesen Honeypot**, kein Key, der auch auf anderen Systemen gilt
- **Cowrie läuft als eigener User `cowrie`** ohne Passwort und ohne sudo
- **Ports 22/23 per `authbind`**, Cowrie braucht kein root
- **`forwarding = false`**: Angreifer können Cowrie nicht als SSH-Tunnel missbrauchen
- **`download_limit_size = 10 MB`**: Malware-Downloads können die Disk nicht füllen
- **Kein Tailscale/VPN auf dem Honeypot**: Er bleibt komplett getrennt vom Homelab
- **OPSEC**: Neutraler VM-Name und Hostname, kein echter Name als Benutzer

---

## Aufbau Schritt für Schritt

<details>
<summary><b>1. VM in GCP erstellen</b></summary>

- Compute Engine → Instanz erstellen
- Name `srv-backup-zh01`, Region `europe-west6`, Typ `e2-medium`, Debian
- HTTP/HTTPS-Firewall **nicht** anhaken
</details>

<details>
<summary><b>2. Echtes SSH auf Port 22222 verschieben</b></summary>

Zuerst die Firewall-Regel für 22222 anlegen, **dann** SSH umstellen, sonst sperrt man sich aus.

```bash
sudo nano /etc/ssh/sshd_config.d/admin-port.conf   # zuerst "Port 22" + "Port 22222"
sudo sshd -t && sudo systemctl restart ssh
sudo ss -tlnp | grep ssh
```
Von aussen auf 22222 testen, erst dann `Port 22` entfernen. Endstand: [config/admin-port.conf](config/admin-port.conf)
</details>

<details>
<summary><b>3. Cowrie installieren</b></summary>

```bash
sudo apt-get install -y python3-pip python3-venv libssl-dev libffi-dev build-essential libpython3-dev python3-minimal authbind
sudo adduser --disabled-password cowrie
sudo su - cowrie

mkdir ~/my-honeypot && cd ~/my-honeypot
python3 -m venv cowrie-env
source cowrie-env/bin/activate
python -m pip install --upgrade pip
python -m pip install cowrie
cowrie init
```
</details>

<details>
<summary><b>4. Ports 22/23 per authbind freigeben</b></summary>

```bash
sudo touch /etc/authbind/byport/22 /etc/authbind/byport/23
sudo chown cowrie:cowrie /etc/authbind/byport/22 /etc/authbind/byport/23
sudo chmod 770 /etc/authbind/byport/22 /etc/authbind/byport/23
```
Cowrie verwendet authbind automatisch, sobald `/etc/authbind/byport/22` existiert.
</details>

<details>
<summary><b>5. cowrie.cfg anpassen</b></summary>

Geänderte Werte: [config/cowrie-aenderungen.cfg](config/cowrie-aenderungen.cfg)

⚠️ Bestehende Zeilen **ändern oder auskommentieren**, nicht doppelt einfügen (siehe [Lessons Learned](#lessons-learned)).
</details>

<details>
<summary><b>6. Fake-Hardware einspielen</b></summary>

```bash
mkdir -p honeyfs/proc txtcmds/usr/bin
# meminfo, nproc, lscpu aus diesem Repo kopieren
bash scripts/make-cpuinfo.sh > honeyfs/proc/cpuinfo
```
</details>

<details>
<summary><b>7. Autostart mit systemd</b></summary>

[config/cowrie.service](config/cowrie.service) nach `/etc/systemd/system/` kopieren:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now cowrie
systemctl status cowrie
```
`Restart=always` startet Cowrie nach einem Absturz automatisch neu.
</details>

---

## Auswertung

**Live zuschauen:**
```bash
tail -f var/log/cowrie/cowrie.log | grep --line-buffered "CMD:"
```

**Bericht über alle Tage:** [scripts/report.sh](scripts/report.sh)
```bash
bash scripts/report.sh
```
Zeigt Zeitraum, Verbindungen (SSH/Telnet), Logins, Top-IPs, Top-Passwörter, Top-Befehle und Malware-Downloads.

**Sessions wie ein Video abspielen:**
```bash
ls -S var/lib/cowrie/tty | head -3
playlog -m 2 var/lib/cowrie/tty/<datei>
```

---

## Lessons Learned

1. **Angriffe beginnen sofort.** Der erste Bot war rund eine Minute nach dem Start da.
2. **`DuplicateOptionError`:** Die von `cowrie init` erzeugte `cowrie.cfg` ist die volle Vorlage, in der viele Optionen schon aktiv sind. Neue Zeilen zusätzlich einzufügen führt zu doppelten Optionen, und Cowrie startet nicht. Gefunden mit:
   ```bash
   grep -n -E '^(listen_endpoints|forwarding)' etc/cowrie.cfg
   ```
3. **Cowrie rotiert die JSON-Logs täglich** (`cowrie.json.YYYY-MM-DD`). Auswertungen müssen alle Dateien lesen.
4. **Erst Firewall öffnen, dann Dienst umstellen.** Sonst sperrt man sich selbst aus.
5. **Browser-SSH der GCP-Konsole bricht oft ab** → PuTTY mit eigenem Key und Keepalive (30 s) ist stabiler, `tmux` schützt laufende Befehle.
6. **Free Trial ≠ Free Tier:** Ohne Upgrade auf ein bezahltes Konto werden nach Ablauf des Trials **alle** Ressourcen gestoppt, auch die eigentlich kostenlose e2-micro.

---

## Repo-Struktur

```
gcp-cowrie-honeypot/
├── README.md
├── config/
│   ├── admin-port.conf          # sshd: echter Zugang auf 22222
│   ├── cowrie-aenderungen.cfg   # geänderte Cowrie-Optionen
│   └── cowrie.service           # systemd-Unit
├── honeyfs/proc/
│   └── meminfo                  # Fake: ~1 TB RAM
├── txtcmds/usr/bin/
│   ├── lscpu                    # Fake: 128 CPUs
│   └── nproc                    # Fake: 128
├── scripts/
│   ├── make-cpuinfo.sh          # erzeugt /proc/cpuinfo mit 128 Kernen
│   └── report.sh                # Auswertung der JSON-Logs
└── docs/
    └── ergebnisse-24h.md        # Ergebnisse und Malware-Analyse
```

---

## Hinweis

Dieses Projekt dient ausschliesslich **Lern- und Forschungszwecken**. Gefangene Malware wird nicht veröffentlicht und nicht ausgeführt. Die genannten IP-Adressen stammen aus Angriffen auf den Honeypot. Dahinter stecken oft selbst kompromittierte Geräte.

---

*Projekt von [Andrija Tadic](https://andrijantadic.ch) · Dezember 2026*
