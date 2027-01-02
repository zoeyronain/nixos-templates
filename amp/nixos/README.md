# amp: CubeCoders AMP for amp.<mc-domain> (NixOS VM, VM 812)

NixOS replacement for VM 145 (Debian 13, `amp.<mc-domain>`, <amp-old-ip>), built
with [nix-amp](https://github.com/whitestrake/nix-amp) (unofficial; AMP 2.8.0.10, the
same version VM 145 runs). VM 812 runs **beside** VM 145 at a temporary
**<amp-ip>** until cutover; VM 145, its game servers and the nginx/edge configs
were not touched while building it.

| Instance   | Web (local)     | Game  | Type          | Java                         | Heap |
|------------|-----------------|-------|---------------|------------------------------|------|
| ADS01      | 0.0.0.0:8080    | -     | ADS           | -                            | -    |
| Velocity01 | 127.0.0.1:8081  | 29565 | VelocityProxy | `java-25-amazon-corretto`    | 1 GB |
| Vanilla01  | 127.0.0.1:8082  | 25565 | Paper         | `java-25-amazon-corretto`    | 8 GB |
| Hardcore01 | 127.0.0.1:8083  | 24575 | Purpur        | `java-25-amazon-corretto`    | 6 GB |
| FTB01      | 127.0.0.1:8084  | 25568 | Forge         | `java-21-amazon-corretto`    | 8 GB |

## Layout
- `flake.nix`, `flake.lock`: nixos-26.11, home-manager, `nix-amp` (follows our nixpkgs).
- `hosts/amp/`: base system, static network (`en*`, .96), Proxmox VMA image
  settings (OVMF, 8 cores, no cloud-init).
- `modules/amp.nix`: `services.amp` (native instances, `createInContainers = false`),
  ADS01 bootstrap (admin `admin`), and `/usr/lib/jvm/java-{21,25}-amazon-corretto`
  links to nixpkgs' Corretto 21/25, the exact Java paths in the instances' configs.
  Corretto 25 is also `java` in every shell.
- `scripts/copy-backups.sh`: streams each instance's newest backup zip from VM 145
  (idle IO priority, `pv` rate limit, SHA-256 verified) to `/home/amp/migration/<I>/`.
- `modules/backups.nix`: `/mnt/10tb`, the Proxmox host's HDD over NFS. The Backuper plugin
  saves Vanilla01 to `/mnt/10tb/minecraftBackups/Vanilla`, so the path must stay the same.

## Secrets (root-only, never in the Nix store)
- `/var/lib/secrets/amp-admin-password`: ADS `admin` password, generated on first boot.
  Read it with `sudo cat /var/lib/secrets/amp-admin-password`; change it in the UI if
  you like (the file is only used for the one-time bootstrap).
- The AMP licence (a second licence, not VM 145's) is entered in the ADS web UI.

## Building / deploying
New VM image (VMA): `nix build .#nixosConfigurations.amp.config.system.build.VMA`, copy
the `.vma.zst` to the host's `/var/lib/vz/dump/`, `qmrestore <file> 812 --storage local-lvm`.

Changes afterwards:
```sh
rsync -a --delete --rsync-path='sudo rsync' --chown=root:root ./ zastra@<amp-ip>:/etc/nixos/
ssh zastra@<amp-ip> sudo nixos-rebuild switch --flake /etc/nixos#amp
```
NixOS switches don't restart running AMP instances (nix-amp sets
`restartIfChanged = false`). Aliases: `amps` (status), `ampsh` (shell as amp),
`ampl` (logs), `rebuild`.

## Restore (done 2026-12-04)
Instances were created through the ADS API (`ADSModule/CreateInstance`, licence from the
activated ADS, not started, StartOnBoot off), then `scripts/restore-instances.sh`:
VM 145's `*.kvp` + `schedule*.json` copied over (not `AMPConfig.conf`/`datastore.dat`),
each zip checked against the SHA-1 in AMP's `Backups.json` and unpacked into
`Minecraft/` (the empty one is kept as `Minecraft.created/`), zip + `Backups.json`
placed in `Backups/`. Friendly names set via `ADSModule/UpdateInstanceInfo`.

Open item: the instances' web UIs are bound to `0.0.0.0` (VM 145: `127.0.0.1`).
`ampinstmgr RebindInstance` would not take arguments here; change it in ADS (instance
settings) if it matters. They are not opened in the firewall: ADS reaches them over localhost.

Firewall: firewalld (`common/modules/firewall.nix`). AMP's own firewall sync is off (nix-amp
supports it only with iptables), so the instances' ports are listed in `modules/amp.nix`;
a new instance or changed port has to be added there.

The copied webhook/email plugin settings are live: starting an instance here sends
the same notifications VM 145 does.

## Cutover (done 2026-12-05)
VM 145's instances were stopped and the `Minecraft/` folders of Vanilla01 and FTB01
copied over as they were at shutdown (tar stream, every path and size checked), replacing
the 2026-12-04 restore, which is kept as `Minecraft.pre-cutover/` in each instance.
Hardcore01 and Velocity01 are retired and were not moved: their instances here stay
stopped. VM 145 is stopped with onboot=0; VM 812 has 48 GB RAM and took over .96
(`site.ip.amp` in the site repo), so the edge and DNS reach it unchanged.

Memory: raised from 32 GB to 48 GB on 2026-12-05 (`memory` and `balloon` both 49152 in
Proxmox). The balloon device is there only so the guest can report its real usage:
without it (`balloon: 0`) Proxmox shows the QEMU process's whole footprint, which sits
at 100% once the JVM heaps and the page cache have touched all RAM. With `balloon`
equal to `memory` nothing is ever taken away from the VM.

## authentik Agent

SSH login with an authentik account (`common/modules/authentik-agent.nix`; details in
[thelounge's README](../../thelounge/nixos/README.md)). The host joins once `secrets/authentik-agent-enroll.env` exists.
