#!/bin/bash
# Install netfailover and configure the eth0/wlan0 NetworkManager profiles.
# Safe to run again: it updates files and settings to match this repo.
#
# Usage:
#   sudo ./install.sh                          # prompts for Wi-Fi if no wlan0 profile exists
#   sudo WIFI_SSID=MyNet ./install.sh          # (re)create the wlan0 profile, prompts for the password
#   sudo WIFI_SSID=MyNet WIFI_PSK=... ./install.sh
#
# The Wi-Fi password is never stored in this repo.
set -euo pipefail

WIRED_DEV=${WIRED_DEV:-eth0}
WIFI_DEV=${WIFI_DEV:-wlan0}
WIRED_CON=${WIRED_CON:-eth0}
WIFI_CON=${WIFI_CON:-wlan0}

cd "$(dirname "$0")"

if [ "$(id -u)" -ne 0 ]; then
  echo "Run as root: sudo $0" >&2
  exit 1
fi

step() { echo "==> $*"; }

con_exists() { nmcli -t -f NAME con show | grep -qx "$1"; }

# --- 1. Files ---
step "Installing files"
install -D -m 755 files/usr/local/sbin/netfailover            /usr/local/sbin/netfailover
install -D -m 644 files/etc/systemd/system/netfailover.service /etc/systemd/system/netfailover.service
install -D -m 644 files/etc/sysctl.d/90-netfailover.conf       /etc/sysctl.d/90-netfailover.conf
# Tuning file: keep local changes if it already exists
if [ -e /etc/default/netfailover ]; then
  if ! cmp -s files/etc/default/netfailover /etc/default/netfailover; then
    echo "    /etc/default/netfailover has local changes; left as is"
  fi
else
  install -D -m 644 files/etc/default/netfailover /etc/default/netfailover
fi

step "Applying sysctl settings"
sysctl --system >/dev/null

# --- 2. Ethernet profile ---
step "Configuring $WIRED_CON profile"
con_exists "$WIRED_CON" || nmcli con add type ethernet ifname "$WIRED_DEV" con-name "$WIRED_CON" >/dev/null
nmcli con modify "$WIRED_CON" \
  connection.interface-name "$WIRED_DEV" \
  connection.autoconnect yes \
  connection.autoconnect-retries 0 \
  ethernet.cloned-mac-address permanent \
  ipv4.method auto \
  ipv4.dhcp-client-id mac \
  ipv4.dhcp-timeout 2147483647 \
  ipv4.dad-timeout 0 \
  ipv4.route-metric 100

# --- 3. Wi-Fi profile ---
step "Configuring $WIFI_CON profile"
if [ -n "${WIFI_SSID:-}" ] || ! con_exists "$WIFI_CON"; then
  [ -n "${WIFI_SSID:-}" ] || read -rp "    Wi-Fi SSID: " WIFI_SSID
  [ -n "${WIFI_PSK:-}" ]  || { read -rsp "    Wi-Fi password: " WIFI_PSK; echo; }
  con_exists "$WIFI_CON" && nmcli con delete "$WIFI_CON" >/dev/null
  nmcli con add type wifi ifname "$WIFI_DEV" con-name "$WIFI_CON" ssid "$WIFI_SSID" \
    wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$WIFI_PSK" >/dev/null
else
  echo "    Keeping existing Wi-Fi network and password (set WIFI_SSID to change them)"
fi
# netfailover keeps this MAC in sync with eth0; setting it here just starts it out right
nmcli con modify "$WIFI_CON" \
  connection.interface-name "$WIFI_DEV" \
  connection.autoconnect no \
  wifi.cloned-mac-address "$(cat /sys/class/net/$WIRED_DEV/address)" \
  wifi.powersave 2 \
  ipv4.method auto \
  ipv4.dhcp-client-id mac \
  ipv4.dad-timeout 0 \
  ipv4.route-metric 600

# Other profiles that autoconnect on the same devices would fight netfailover
others=$(nmcli -t -f NAME,DEVICE,AUTOCONNECT con show | awk -F: -v a="$WIRED_CON" -v b="$WIFI_CON" \
  '$1!=a && $1!=b && $1!="lo" && $3=="yes" {print $1}')
if [ -n "$others" ]; then
  echo "    Warning: these profiles also connect automatically and may interfere:"
  echo "$others" | sed 's/^/      - /'
  echo "    Turn them off with: sudo nmcli con modify \"<name>\" connection.autoconnect no"
fi

# --- 4. Service ---
step "Enabling netfailover service"
systemctl daemon-reload
systemctl enable netfailover >/dev/null 2>&1
systemctl restart netfailover

sleep 3
systemctl --no-pager --lines=5 status netfailover || true
echo
echo "Done. Follow the log with: journalctl -u netfailover -f"
