# edge — NixOS + Home Manager (nginx + Bluesky PDS)

```
flake.nix                    nixos-26.11 + home-manager release-26.11, host `edge`
hosts/edge/default.nix       base system, admin user, sshd, firewall
hosts/edge/hardware-configuration.nix   Proxmox LXC module (CT 802 on pve)
modules/nginx.nix            nginx serving nginx/conf.d/*.conf unchanged, certbot renew timer
modules/cloudflare-real-ip.nix   real visitor addresses for names behind the Cloudflare proxy
modules/bluesky-pds.nix      services.bluesky-pds on 127.0.0.1:3002, data in /var/lib/pds
home/default.nix             Home Manager: fish, starship, git, admin abbreviations
nginx/conf.d/                copies of the 26 active ../conf.d/*.conf files
scripts/migrate-to-edge.sh   pushes PDS data + pds.env + pve cert/key to the host
```

## Before installing
1. SSH public key is set in `hosts/edge/default.nix` (password SSH is disabled).
2. `hosts/edge/hardware-configuration.nix` targets a Proxmox LXC (unprivileged, nesting=1). New containers:
   build `.#nixosConfigurations.edge.config.system.build.tarball` and upload it as a fresh template.
3. certbot includes the Cloudflare DNS plugin. The renewal configs in `/etc/letsencrypt/renewal/` point at a
   Cloudflare credentials `.ini` (`dns_cloudflare_credentials`); make sure that file comes over too (0600 root).

## After first boot
```
./scripts/migrate-to-edge.sh zastra@<host>        # PDS data, pds.env, pveproxy cert
LETSENCRYPT_TARBALL=le.tar.gz WWW_TARBALL=www.tar.gz ./scripts/migrate-to-edge.sh zastra@<host>
```
The PDS unit stays inactive until `/var/lib/secrets/pds.env` exists.

## Secrets never enter the Nix store
`pds.env`, TLS private keys and `/etc/letsencrypt` are copied by the script, not referenced from Nix.
Keep `../pds/.env`, `../pveproxy-ssl.key`, etc. out of this directory.

## authentik Agent

SSH login with an authentik account (`modules/authentik-agent.nix`, copied from thelounge; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
