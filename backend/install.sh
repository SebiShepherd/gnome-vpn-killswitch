#!/bin/bash
set -euo pipefail

USAGE="usage: sudo ./install.sh <wireguard-iface> <fwmark>   (e.g. wg0 0xcab3)"
if [ "$(id -u)" -ne 0 ]; then
  echo "$USAGE" >&2
  exit 1
fi

IFACE="${1:?$USAGE}"
FWMARK="${2:?$USAGE}"
TARGET_USER="${SUDO_USER:?run via sudo, not as root directly}"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

install -d -m 755 /usr/local/libexec/gnome-vpn-killswitch
install -m 755 "$DIR/toggle" /usr/local/libexec/gnome-vpn-killswitch/toggle

install -d -m 755 /etc/gnome-vpn-killswitch
cat > /etc/gnome-vpn-killswitch/config <<EOF
VPN_IFACE=$IFACE
VPN_FWMARK=$FWMARK
EOF
chmod 644 /etc/gnome-vpn-killswitch/config

install -m 644 "$DIR/com.github.sebischaefer.gnomevpnkillswitch.policy" \
  /usr/share/polkit-1/actions/com.github.sebischaefer.gnomevpnkillswitch.policy

sed "s/__USER__/$TARGET_USER/" "$DIR/49-gnome-vpn-killswitch.rules.template" \
  > /etc/polkit-1/rules.d/49-gnome-vpn-killswitch.rules
chmod 644 /etc/polkit-1/rules.d/49-gnome-vpn-killswitch.rules

install -m 644 "$DIR/gnome-vpn-killswitch-restore.service" \
  /etc/systemd/system/gnome-vpn-killswitch-restore.service
systemctl daemon-reload
systemctl enable gnome-vpn-killswitch-restore.service

install -m 755 "$DIR/70-gnome-vpn-killswitch-uplink.dispatcher" \
  /etc/NetworkManager/dispatcher.d/70-gnome-vpn-killswitch-uplink

# Older versions refreshed the rules from a dispatcher hook; no longer needed.
rm -f /etc/NetworkManager/dispatcher.d/50-gnome-vpn-killswitch

echo "installed. try: pkexec /usr/local/libexec/gnome-vpn-killswitch/toggle on"
