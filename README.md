# gnome-vpn-killswitch

A native GNOME Quick Settings toggle for a strict VPN kill switch, independent of
the VPN connection toggle itself.

## Why

GNOME/NetworkManager has no built-in kill switch. Commercial VPN clients (Surfshark,
NordVPN, ...) ship one inside their own app, hidden behind a proprietary GUI. This
project exposes the same behavior as a plain GNOME Shell Quick Settings toggle, backed
by a static nftables rule set — no polling, no event-race, no vendor lock-in.

## Design

- **Backend**: an nftables table that, while loaded, allows traffic only via the
  VPN interface (+ loopback + established/related) and WireGuard's own encrypted
  packets, recognized by the tunnel's fwmark. No dispatcher hook, no polling —
  the rule is either loaded or not, so if the VPN interface goes down for *any* reason
  while the kill switch is on, traffic is blocked automatically as a side effect of the
  rule itself.
- **Privilege boundary**: a small root helper script (`backend/toggle`) loads/
  unloads the nftables table. A Polkit policy authorizes the toggle without a password
  prompt on every click.
- **Frontend**: a GNOME Shell extension adding a "Kill Switch" toggle to the Quick
  Settings VPN menu, calling the helper via `pkexec`.

Behavior is strict-only for v1: VPN toggle and Kill Switch toggle are independent —
to get unprotected internet you must turn both off. See project history / issues for
a possible "soft" mode (only block on unintended drops) — not natively detectable
without the extension itself owning the disconnect action.

### Why fwmark, not the endpoint IP

VPN endpoint hostnames are often round-robin: every DNS lookup returns different
server IPs. An allow-list of resolved IPs therefore breaks reconnects whenever
NetworkManager picks a server the list doesn't contain — the tunnel shows as
connected but the handshake is dropped. WireGuard instead tags every packet it
sends itself with the tunnel's fwmark, so the rule `meta mark <fwmark> accept`
lets the handshake reach whatever server was chosen, while application traffic
(unmarked) stays blocked. This is the same mechanism as the kill switch example
in the `wg-quick(8)` man page.

## Setup

1. Give the WireGuard profile a fixed fwmark. NetworkManager otherwise picks one
   automatically, which may change:

   ```bash
   nmcli connection modify "<vpn profile>" wireguard.fwmark 0xcab3
   ```

   If long-lived connections (WebSockets, large downloads) keep dropping while
   small requests and pings work, lower the tunnel MTU. WireGuard's default of
   1420 assumes a 1500-byte path, which DSL/PPPoE, mobile networks or paths that
   drop "packet too big" replies don't provide. 1280 (the IPv6 minimum) is a safe
   fallback:

   ```bash
   nmcli connection modify "<vpn profile>" wireguard.mtu 1280
   ```

2. Install the backend:

   ```bash
   sudo backend/install.sh <wireguard-iface> 0xcab3
   ```

3. Install the extension, then log out and back in:

   ```bash
   ln -s "$PWD/extension" ~/.local/share/gnome-shell/extensions/gnome-vpn-killswitch@sebischaefer.github.io
   gnome-extensions enable gnome-vpn-killswitch@sebischaefer.github.io
   ```

## Configuration

`/etc/gnome-vpn-killswitch/config` (see `backend/config.example`). Besides the VPN
interface and fwmark written by `install.sh`, optional settings:

- `EXTRA_IFACES` / `EXTRA_ENDPOINTS`: further tunnels that stay usable, e.g. a
  WireGuard link to your home network.
- `ALLOW_LAN=yes`: private and link-local destinations (LAN, Docker, IPv6 neighbor
  discovery). Also fixes reconnecting when your DNS server is on the LAN (issue #2).
- `ALLOW_DNS=yes`: DNS to any server while the tunnel is down. Leaks DNS queries,
  not traffic, during the outage.

Changes take effect on the next `toggle on`.

## Boot behavior

The last on/off state is stored in `/var/lib/gnome-vpn-killswitch/state`. A
systemd unit (`gnome-vpn-killswitch-restore.service`, enabled by `install.sh`)
re-loads the rules before the network comes up, so a kill switch that was on
stays on across reboots — there is no window at boot where traffic leaves
outside the tunnel. `EXTRA_ENDPOINTS` can't be resolved that early and are only
added on the next manual `toggle on`; `EXTRA_IFACES` work from the start.

With the kill switch on at boot you have no internet until the VPN connects, so
let it connect automatically — but not via the profile's own autoconnect. NM may
activate a WireGuard profile before Wi-Fi is up (typically on resume): the
endpoint hostname can't be resolved, DNS then points into the dead tunnel, and
nothing works until the VPN is turned off. Instead, set `VPN_PROFILE` in the
config; a dispatcher hook installed by `install.sh` connects it once Wi-Fi or
Ethernet is up:

```bash
nmcli connection modify "<vpn profile>" connection.autoconnect no
echo 'VPN_PROFILE="<vpn profile>"' | sudo tee -a /etc/gnome-vpn-killswitch/config
```

Emergency off, e.g. if the VPN can't connect:

```bash
pkexec /usr/local/libexec/gnome-vpn-killswitch/toggle off
```

## Status

Early scaffold. Not yet functional end to end.

## Prior art

- `wg-quick(8)`: fwmark-based kill switch via `PostUp`/`PreDown` iptables rules,
  only active while the interface exists.
- Mullvad, Proton VPN: built into their own apps; Mullvad allows the exact relay
  its daemon picked, Proton routes all traffic into a dummy interface.
- [0xtf/VPN-Killswitch](https://github.com/0xtf/VPN-Killswitch) — dispatcher-based,
iptables, CLI-only, tied to a specific VPN profile, no GUI toggle. Different
mechanism (event-triggered vs. static rule), no code reused.

## License

MIT
