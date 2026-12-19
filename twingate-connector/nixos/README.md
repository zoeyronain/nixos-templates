# twingate-connector — NixOS + Home Manager (Twingate Connector)

Replaces the Ubuntu community-script CT 114. Runs as CT 806 at **<twingate-connector-ip>**, the same IP
CT 114 had. It's the Connector for the Twingate network `zoeyastra`. It's outbound-only, so it has no
listening ports and nothing on the LAN points at it.

```
flake.nix                          nixos-26.11 + home-manager release-26.11, host `twingate-connector`
hosts/twingate-connector/          base system, admin user, sshd; Proxmox LXC (CT 806)
pkgs/twingate-connector.nix        the official .deb from packages.twingate.com, patched for Nix
modules/twingate-connector.nix     systemd unit = upstream's (DynamicUser, sandboxed, watchdog)
home/default.nix                   Home Manager: zsh, starship, git, tg* aliases
scripts/migrate-twingate.sh        stop old connector, move its config, start the new one
```

No ddclient: this host owns no DNS records.

## Secret
`/var/lib/secrets/twingate-connector.env` (root, 0600) holds the network name and the connector's
access and refresh tokens. It's the old `/etc/twingate/connector.conf` moved unchanged. The service
doesn't start until the file exists. Run only one host with these tokens at a time.

## Updating the connector
1. Look up the newest `twingate-connector` amd64 entry in
   <https://packages.twingate.com/apt/Packages>.
2. Put its `Filename` (as the URL) and `SHA256` into `pkgs/twingate-connector.nix`.
3. Compare `share/twingate-connector/upstream.service` in the new build with the unit in
   `modules/twingate-connector.nix`.
4. Run `rebuild`.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
