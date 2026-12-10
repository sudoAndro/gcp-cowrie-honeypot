#!/bin/bash
# Honeypot-Bericht aus den Cowrie-JSON-Logs (inkl. rotierte Tagesdateien).
# Eigene Tests von 127.0.0.1 werden ignoriert.
#
# Verwendung (als User cowrie im Cowrie-Ordner, benötigt jq):
#   bash scripts/report.sh
LOGS=(var/log/cowrie/cowrie.json*)   # inkl. rotierte Tagesdateien

q()   { jq -r "select(.src_ip != \"127.0.0.1\") | $1" "${LOGS[@]}"; }
top() { sort | uniq -c | sort -rn | head -"${1:-10}"; }

echo "=== Zeitraum ==="
q '.timestamp' | sort | sed -n '1p;$p'

echo -e "\n=== Verbindungen ==="
echo "Total:          $(q 'select(.eventid=="cowrie.session.connect") | .src_ip' | wc -l)"
echo "Eindeutige IPs: $(q 'select(.eventid=="cowrie.session.connect") | .src_ip' | sort -u | wc -l)"
q 'select(.eventid=="cowrie.session.connect") | .protocol' | top

echo -e "\n=== Logins ==="
echo "Erfolgreich:    $(q 'select(.eventid=="cowrie.login.success") | .eventid' | wc -l)"
echo "Fehlgeschlagen: $(q 'select(.eventid=="cowrie.login.failed") | .eventid' | wc -l)"

echo -e "\n=== Top 10 Angreifer-IPs ==="
q 'select(.eventid=="cowrie.session.connect") | .src_ip' | top

echo -e "\n=== Top 10 Benutzer / Passwort ==="
q 'select(.eventid | startswith("cowrie.login")) | "\(.username) / \(.password)"' | top

echo -e "\n=== Top 10 Befehle ==="
q 'select(.eventid=="cowrie.command.input") | .input' | top

echo -e "\n=== Downloads (Malware) ==="
q 'select(.eventid=="cowrie.session.file_download") | "\(.src_ip)  \(.url)"' | top 20
