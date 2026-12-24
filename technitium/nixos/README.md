# technitium — NixOS + Home Manager (Technitium DNS Server)

The LAN's DNS server, replacing the router's built-in DNS. Runs as CT 808 at **<technitium-ip>**.

```
flake.nix                  nixos-26.11 + home-manager release-26.11, host `technitium`
hosts/technitium/          base system, admin user, sshd; Proxmox LXC (CT 808)
modules/technitium.nix     technitium-dns-server (nixpkgs) + first-start settings
modules/tftp.nix           TFTP (atftpd) serving netboot.xyz; DHCP port 67/udp
scripts/                   configure-blocking.sh, configure-pxe.sh (Technitium API)
home/default.nix           Home Manager: zsh, starship, git, td* aliases
```

No ddclient: this host owns no DNS records.

## Using it
- **DNS:** `<technitium-ip>`, port 53, UDP and TCP.
- **Web console:** <http://<technitium-ip>:5380>, LAN only. The user is `admin`; the password is in
  `/var/lib/secrets/technitium-admin-password` on the CT (run the `tdpw` alias).
- **Router:** set the DHCP server's DNS server to `<technitium-ip>`, so clients get it in their leases.

## Configuration
The `DNS_SERVER_*` variables in `modules/technitium.nix` only seed the **first** start. After that,
Technitium's config lives in `/var/lib/private/technitium-dns-server` and you change it in the web
console. That directory is the thing to back up. The seeded settings:
- **Upstream:** Cloudflare and Quad9 over DNS-over-HTTPS.
- **Recursion:** allowed for private networks only.
- **Blocking:** off at first; `scripts/configure-blocking.sh` turns it on (see below).
- **Logs:** kept 30 days. **Stats:** kept 365 days.

## Ad blocking
`scripts/configure-blocking.sh` carries the Pi-hole's setup (CT 116, now CT 814 at .162, the backup DNS: see `../../pihole`) over through Technitium's API. It's
the record of that setup, and it's safe to re-run:
```
ssh zastra@<technitium-ip> 'sudo bash -s' < scripts/configure-blocking.sh
```
- **Block lists:** the Pi-hole's three (StevenBlack, hagezi pro, oisd big), refreshed every 24 h.
  Blocked names answer NXDOMAIN. r0xd4n3t's list was dropped because it blocked valid sites such as
  `ipchicken.com` and `icanhazip.com`.
- **Allowed zone:** the Pi-hole's allowlist, plus `mangadex.org`.
- **Blocked zone:** the Pi-hole's deny regexes as domains (Samsung ads/telemetry, Roku ads/logs).
  Both zones cover subdomains, which is what the `(\.|^)domain$` regexes did.
- **Why was this blocked?** `dig @<technitium-ip> <name> TXT` names the list that matched.

With the lists loaded, the CT uses about 550 MB. Its memory was raised to 3 GB with
`pct set 808 --memory 3072` for headroom while lists reload.

## Network boot (PXE)
Technitium's DHCP scope `Default` (web console → DHCP → Scopes) can boot UEFI machines into the
[netboot.xyz](https://netboot.xyz) menu:
- **TFTP** (`modules/tftp.nix`): atftpd serves `netboot.xyz-snp.efi`, `netboot.xyz.efi` and
  `netboot.xyz.kpxe` from release 3.0.3, pinned by hash (to update: bump `version` and the three
  hashes there). Port 69/udp, LAN only. Test it: `curl -o x.efi tftp://<technitium-ip>/netboot.xyz-snp.efi`.
- **Scope:** range, lease time, DNS and reservations are set in the web console.
  `scripts/configure-pxe.sh` sets only the boot fields (boot file `netboot.xyz-snp.efi`, next
  server = this host) and never turns the scope on or off; safe to re-run:
  ```
  ssh zastra@<technitium-ip> 'sudo bash -s' < scripts/configure-pxe.sh
  ```
- **UEFI only:** a scope has one boot file. For a BIOS machine, set the boot file to
  `netboot.xyz.kpxe` instead.
- **Turning DHCP on:** once the router's old leases have run out, switch the router's DHCP server
  off, then web console → DHCP → Scopes → `Default` → **Enable**. Port 67/udp is already open (to
  every source: a client without an address sends from 0.0.0.0). Going back = disable the scope,
  turn the router's DHCP on again.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
