# netfailover

Ethernet-to-Wi-Fi failover for NetworkManager hosts, with both interfaces sharing one MAC so DHCP hands out the same IP either way.

- Uses Ethernet when it's healthy: carrier up, has an IPv4 address, and the gateway answers pings.
- Falls back to Wi-Fi on link loss, or after 3 failed checks.
- Returns to Ethernet after one good check following link loss, or after 3 good checks following ping failures.
- Wi-Fi borrows Ethernet's hardware MAC. The MAC is copied at runtime, so the setup works on any hardware.

## Install

```sh
sudo ./install.sh                       # prompts for SSID/password if no Wi-Fi profile exists
sudo WIFI_SSID=MyNet ./install.sh       # replace the Wi-Fi network
```

Re-run after changing anything in `files/`. Running it again is safe.

Interfaces other than `eth0`/`wlan0`: pass `WIRED_DEV`, `WIFI_DEV`, `WIRED_CON`, `WIFI_CON` to `install.sh`, and set the same variables in `/etc/default/netfailover`.

## Layout

`files/` mirrors the target paths:

| Path | Purpose |
|---|---|
| `/usr/local/sbin/netfailover` | daemon |
| `/etc/systemd/system/netfailover.service` | unit |
| `/etc/default/netfailover` | tuning; local edits are kept on reinstall |
| `/etc/sysctl.d/90-netfailover.conf` | `rp_filter=2`, so Ethernet health pings get replies while Wi-Fi holds the default route |

## Why not bonding or a dispatcher script

Both were tried first:
- **`active-backup` bond:** its link check (miimon) only sees carrier, not a dead upstream, and it handled MAC behaviour across Wi-Fi poorly.
- **NM dispatcher script:** event-only, so it couldn't health-check.

Logs: `journalctl -u netfailover -f`
