# NixOS desktop (dendritic)

NixOS unstable · flake-parts · import-tree · Home Manager · disko/btrfs · Hyprland (Lua) +
Noctalia, Umbriel · CachyOS kernel · NVIDIA open + CUDA · Steam/Lutris · lanzaboote.

The day-to-day guide (sessions, monitors, keybinds, login apps, default apps) is the
GitBooks page "NixOS desktop"; this file covers the repo, the VM, secrets and installs.

## How it's organised

Every `.nix` file under `modules/` is a **flake-parts module**, imported automatically by
[import-tree](https://github.com/vic/import-tree). There are no `imports = [ ./foo.nix ]`
lists: add a file and it's live, delete it and it's gone. Paths with a `_`-prefixed segment
(e.g. `_hardware-configuration.nix`) are skipped, for plain NixOS modules.

Each file implements **one feature** and writes its lower-level modules into
`flake.modules.<class>.<aspect>`:

```nix
# modules/desktop/noctalia.nix — both halves of one feature in one file
{ inputs, ... }: {
  flake.modules.nixos.desktop       = { services.upower.enable = true; … };
  flake.modules.homeManager.desktop = { imports = [ inputs.noctalia.homeModules.default ]; … };
}
```

Aspects are merged by name, so only these exist:

| Aspect | What's in it |
|---|---|
| `base` | nix settings, boot, CachyOS kernel, locale, networking, user, Home Manager, sops-nix, CLI tools |
| `desktop` | Hyprland, Umbriel, Noctalia, greetd, PipeWire, fonts, kitty, Stylix (duskfox), writable `mimeapps.list`, and the apps in `modules/apps`: Waterfox, Firefox, ungoogled-chromium, Fluxer, Sunbird (Discord's native client with plugins, starts at login; run `sunbird` once to install; `sync-sunbird OTHER_HOME` brings its settings from another install, the login is asked once), Vesktop (off, `desktop.vesktop.enable`), Telegram, Signal, The Lounge (Electron tray app), YouTube Music, Spotify, mpv, VLC, yt-dlp with ffmpeg and deno, GnuPG (`gpg`, with a Qt passphrase window), Jellyfin MPV Shim, ONLYOFFICE, Betterbird (Thunderbird fork that closes to the tray, starts at login), Nextcloud, Krita, Luciole (default file manager), Nemo, Ark, 7-Zip (with RAR), rar/unrar, GParted (NTFS/exFAT/FAT tools), Bitwarden, OpenLinkHub, Piper; from `modules/hardware`: OpenRGB, Gearshift (G903, from the fork) and the G903 debounce filter |
| `nvidia` | NVIDIA open driver, VA-API, CUDA toolkit + cache |
| `amdgpu` | the Radeon 610M iGPU (`/dev/dri/igpu`); hides Mesa's ARM Mali driver from Vulkan apps (`VK_LOADER_DRIVERS_DISABLE`), which prints "failed to connect to vdrm backend" since Mesa 26.3.3 |
| `ryzen-smu`, `uhwmon` | CPU SMU access (`zensmu`), sensor kernel module + `lm_sensors` |
| `secureboot` | lanzaboote (keys from CachyOS, or its own with `standalone`) |
| `gpu-unlock` | experimental boot entry, see below |
| `standalone` | the desktop without CachyOS, see below |
| `gaming` | Steam (Proton-GE, Proton-CachyOS, gamescope), gamemode, MangoHud, Heroic, Prism Launcher, Lutris, protonup-rs, Moonlight, VODKA launcher deps (`nix-ld`, umu-launcher), ViceLauncher start command (`steam-run`), the iFruit Companion's ports (TCP 8765 and 8766, home network only), Lucid (launcher for the GTA VI compatibility builds) |
| `vfio` | GPU passthrough to a Windows VM: AMD IOMMU, vfio modules, libvirt + virt-manager, OVMF, swtpm; the login sessions per GPU |
| `dev` | VS Code, Zed, Claude Code, Codex CLI, oh-my-pi, antigravity-cli, Python 3, Ghidra + UEFI tools, Amazon Corretto 17/21/25 (25 is `java`; all under `~/.jdks`), Termius, Unity Hub, Android Studio + `adb`/`fastboot`, Flutter, devenv + direnv, authentik Agent (SSH with the authentik account; run `ak config setup` once), OpenCode and a local language model (llama.cpp, see below), `ai-bench` + `ai` (compare Claude Code, Codex, Antigravity and the local model, see below) |

### The helpers in `modules/lib/`

- **`meta.nix`** — shared values (`config.my.username`, `config.my.timeZone`). Any file
  reads them from the top-level `config`; nothing uses `specialArgs`.
- **`home-manager-aspects.nix`** — for every `homeManager.<aspect>`, the NixOS aspect of
  the same name gets it as a HM shared module. Importing `nixos.desktop` on a host brings
  `homeManager.desktop` along; no file ever touches `home-manager.users`.
- **`configurations.nix`** — declare a host as `configurations.nixos.<name>.module` (any
  number of files may add to it) and you get `nixosConfigurations.<name>`, plus
  `checks.<system>.nixos-<name>` and, if it uses disko, `checks.<system>.disko-<name>`.
- **`flake-parts.nix`**, **`formatter.nix`** — systems, `flake.modules`, `nix fmt`.
  `nix fmt` is nixfmt, but the repo is formatted with alejandra and CI checks that: run
  `nix run nixpkgs#alejandra -- --check <files>` before pushing, never `nix fmt`.

### Layout

```
flake.nix                    inputs only; outputs = import-tree ./modules
modules/
  lib/                       the plumbing above
  system/                    base aspect
  desktop/                   desktop aspect (the Hyprland, Umbriel and Noctalia configs
                             come from the private `site` input)
  apps/                      desktop apps
  dev/  gaming/  hardware/   dev / gaming aspects; hardware/ holds nvidia, amdgpu, vfio, ...
  hosts/desktop/             host: aspect list, disko layout, hardware config
  checks/vm-test.nix         QEMU boot test
```

**Add an app**: drop a file in the right folder writing to the right aspect.
**Add a host**: `modules/hosts/<name>/<name>.nix` setting `configurations.nixos.<name>.module`.

## Windows VM with GPU passthrough (`vfio` aspect)

Dual GPU, dynamic: the NVIDIA card stays on the host (CUDA works) until the VM starts;
libvirt then unbinds it from the nvidia driver, hands it to vfio-pci, and takes it back
when the VM stops. Needs an AMD CPU with IOMMU/SVM on in the BIOS. The module
(`modules/hardware/vfio.nix`) sets `amd_iommu=on iommu=pt`, loads the vfio modules, and
enables libvirtd (OVMF, swtpm), virt-manager and the `libvirtd`/`kvm` groups for the user.
`vfio.vmName` (default `win11`) is the libvirt domain the hook acts on.

One-time setup:

1. Checked on this machine (`lspci -knn`, IOMMU groups): the RTX 4080 SUPER and its audio
   function are alone in IOMMU group 13, so nothing else needs to move with them. After
   `nixos-rebuild switch` and a reboot, `ls -l /dev/dri/igpu` should exist.
2. Two Hyprland sessions at the login screen (the greeter remembers the last one). The default
   `Hyprland` renders on the NVIDIA card only (`/dev/dri/dgpu`; monitors are matched by
   description, so connector names do not matter). `Hyprland (iGPU, VM)` renders on the Radeon 610M only
   (`/dev/dri/igpu`, matched by the `amdgpu` driver because its PCI address moves; the Alienware on its HDMI cable, with GL/EGL/Vulkan/VA-API on Mesa) and
   leaves the NVIDIA card idle. **To play in the VM: log out, pick `Hyprland (iGPU, VM)`, then
   start the VM**; log out and pick `Hyprland` again afterwards. One GPU per session also
   stops the Alienware (cabled to both GPUs) from showing up twice. To run a host program on
   the NVIDIA card in the iGPU session use `nvidia-offload <program>` (CUDA needs nothing);
   close it before starting the VM. A third session, `Hyprland (any GPU)`, sets no GPU
   list at all (Hyprland picks); it is for running this config inside a test VM, where
   `/dev/dri/dgpu` (and, without the iGPU passed in, `igpu`) doesn't exist and a session
   that names it crashes with "Explicit device ... not found".
3. In virt-manager create the VM named `win11` (UEFI firmware, TPM 2.0 emulated, Windows
   ISO + virtio-win ISO), then **Add Hardware > PCI Host Device** for the GPU and its
   audio function (leave them managed). On this machine: the RTX 4080 SUPER at `01:00.0`
   (`10de:2702`) and its HDMI audio at `01:00.1` (`10de:22bb`, bound to `snd_hda_intel`
   on the host; libvirt moves both). Plug a monitor into the NVIDIA card. Also add
   the chipset USB controller, at `0a:00.0` since 2026-12-10 (`1022:43fc`, group 22; its only other group member is
   a PCI bridge, which vfio ignores) as a PCI host device. Seven of the nine rear USB-A ports
   are on it (measured with `usb-ports.sh map`, see the table below), plus the
   Razer keyboard, USB audio, Bluetooth and dongles, so all of that moves to
   Windows while the VM runs. **The host keeps the CPU's `…:00.4` controller** (bus number moves with the iGPU, seen at
   `70` and `71`): its two rear ports
   are the *Ultra USB Power bottom* and *orange bottom* ports. The LIGHTSPEED receiver
   (`046d:c539`) goes in one, the other stays free for a keyboard if you need the host with the VM
   running. The mouse then works on NixOS always; to use it in Windows, plug the mouse's cable
   (it shows up as `046d:c091`, the G903 itself) into one of the seven chipset ports. (`…:00.3` has no rear port.)

   | Rear USB-A port | Controller | Bus-port seen |
   |---|---|---|
   | left column, 1st-4th (top to bottom) | chipset (`0a:00.0`) | 8-7, 8-6, 8-9, 8-8 |
   | Ultra USB Power, top | chipset (`0a:00.0`) | 8-3 |
   | Ultra USB Power, bottom | CPU `…:00.4` (host) | 5-1 |
   | orange (Lightning Gaming), top | chipset (`0a:00.0`) | 8-2 |
   | orange, bottom | CPU `…:00.4` (host) | 5-2 |
   | blue, under the LAN port | chipset (`0a:00.0`) | 8-4 |
4. Find the ports (all USB-A on the X870 Steel Legend WiFi, so each connector is one root
   port of one controller): `desktop/nixos/scripts/usb-ports.sh` lists every controller,
   its IOMMU group, root ports and devices; `usb-ports.sh wizard` has you plug the
   mouse receiver, controller and keyboards in one at a time and says which controller each
   landed on; `usb-ports.sh plan` checks the split above and says what to move (for example
   the receiver from the chipset controller to the host one). `usb-ports.sh map` walks one device (the Corsair Slipstream receiver by default) across
   the back-panel USB-A ports (4 left, 2 Ultra USB Power, 2 orange Lightning Gaming, 1 blue)
   and prints which controller each port is on, so you know where to plug what. Re-run `plan` until it has no `!` lines.
   Single devices can still be passed instead with `vfio.usbDevices` (a list of
   `vendor:product`, empty by default): they attach when the VM starts or the device is
   plugged in (`journalctl -u 'vfio-usb-attach@*'`), hubs are skipped.
5. Start the VM; stop it and the card returns to the host. If the VM has the card
   attached, the hook first stops nvidia-persistenced (it comes back when the VM
   stops). If anything else still has the card open, the start is refused and the
   error lists each process: close those and start again. Without this check, libvirt
   would try to unbind a busy card, which hangs the NVIDIA driver and libvirtd until a
   reboot. GPU monitoring tools and widgets (`nvtop`, a bar's GPU temperature) count.

## Dev shell (devenv)

`nix develop --no-pure-eval` (or `direnv allow` with an `.envrc` containing
`use flake . --no-pure-eval`) gives a shell with nixd, nixfmt, sops, age, ssh-to-age and nvd.
It's defined in `modules/lib/devshell.nix` via devenv's flake-parts module. devenv needs the
working directory, hence `--no-pure-eval`.

For other projects, the `dev` aspect installs the `devenv` CLI with direnv + nix-direnv:
`devenv init` in a repo, then `direnv allow`.

## Secrets (sops-nix)

Secrets live encrypted in `secrets/secrets.yaml`; `.sops.yaml` lists who can decrypt them.
Until that file exists, sops-nix is inert and everything builds without it.

1. `.sops.yaml` is generated by `scripts/age-keys.sh`: an admin key (`&admin`, your
   `~/.config/sops/age/keys.txt`) and the desktop's own key (`&host`). Both private
   keys are kept in Vaultwarden (`nixos-age/admin`, `nixos-age/desktop`).
2. The desktop's private key must be at `/var/lib/sops-nix/key.txt` on the machine (copy
   it in at install, mode 600, owned by root) so secrets decrypt on first boot; nothing
   generates it, so a missing key is an activation error, not a silent new key. After
   changing recipients, run `sops updatekeys` on every file in `secrets/`.
3. `sops secrets/secrets.yaml` to create/edit, then `git add secrets/secrets.yaml`.
4. Declare secrets in the feature that uses them:
   ```nix
   flake.modules.nixos.base.sops.secrets."wifi/home" = { };        # → /run/secrets/wifi/home
   flake.modules.homeManager.dev.sops.secrets.github-token = { };  # → ~/.config/sops-nix/secrets/github-token
   ```

### Private `site` input (GitHub token)

The Hyprland/Noctalia config comes from the private `zoeyronain/nixos-site` repo, so
Nix needs a GitHub token to fetch it. Create a fine-grained token with read-only
Contents access to that repo only, then `sops secrets/github-token`, make the file's
content just the token (`github_pat_...`, nothing else), and `git add` it. The config
renders `access-tokens = github.com=<token>` from it into `/run/secrets/rendered/`
(readable by `wheel`) and includes that from the Nix config, for both `nix` and
`nixos-rebuild`, so the `=` can't get lost while editing. Until the file exists this is
inert.

Never commit `keys.txt`; only the encrypted YAML and `.sops.yaml` go in git.

## GPU unlock (experimental, separate boot entry)

`modules/hardware/gpu-unlock.nix` packages
[gpu-unlock-ada](https://github.com/JustAResearcher/gpu-unlock-ada): a kernel module that
runs before the NVIDIA driver and lifts the Ada tensor-throughput limit (about 2x FP16/BF16
with FP32 accumulate) on the RTX 4080 SUPER (`10de:2702`; the project lists it as tested
on one card, exact PCI address, `ad103_experimental`). It runs a community payload on the
GPU's security processor: read its README first. It is **not** in the normal boot. The
build adds a second boot entry, `gpu-unlock` (a NixOS specialisation), whose initramfs
carries the module and locally generated firmware (NVIDIA 610.43.03 inputs, pinned by
SHA-256) and whose command line selects `gpu_unlock.targets=<vfio.dgpuPciAddress>`.

1. `sudo nixos-rebuild boot --flake .#desktop`, then **power off** (a warm reboot is not
   guaranteed to give the card a fresh state; cut AC for ~30 s on the first try) and pick
   `gpu-unlock` in the boot menu.
2. Check `journalctl -k -b | grep gpu_unlock` for `gpu_unlock: unlocked`, and that
   `nvidia-smi` is healthy. The normal entry stays available if anything is off.
3. Set `gpuUnlock.pciAddress` if the card isn't at `0000:01:00.0` (`lspci -D`).

## Secure Boot

This host imports `standalone` (CachyOS is gone since 2026-12-19), so the dual-boot steps
below are only for going back to it.

**With CachyOS still installed** (`desktop.cachyos.present = true`, the dual-boot setup):
lanzaboote signs NixOS's boot files with the sbctl keys CachyOS already uses, so Secure
Boot stays on for both systems. The keys are not in this repo. Once, before the first
rebuild with this change:

1. Copy the keys: `sudo cp -a /mnt/cachyos/@/var/lib/sbctl /var/lib/` (the CachyOS
   root is mounted at `/mnt/cachyos`). Check `sudo ls /var/lib/sbctl/keys`.
2. `sudo nixos-rebuild boot --flake .#desktop` (use `boot`, not `switch`, the first time).
3. `sudo sbctl verify`: the NixOS boot files should show as signed.
4. Reboot with Secure Boot ON and pick NixOS. Until step 4 works, keep CachyOS
   reachable (or be ready to switch Secure Boot off in the firmware).

If the firmware ever drops the keys, re-enroll from CachyOS with `sbctl enroll-keys`.

**Without CachyOS** (the `standalone` aspect, which this host imports): lanzaboote creates
its own keys in `/var/lib/sbctl` on the first rebuild. Enroll them once:

1. Put the firmware in Secure Boot **setup mode** (clear/delete the Platform Key in the
   firmware menu; keep Secure Boot enabled).
2. `sudo nixos-rebuild boot --flake .#desktop`, then `sudo sbctl verify`.
3. `sudo sbctl enroll-keys --microsoft` (`--microsoft` keeps the vendor keys the NVIDIA
   card's firmware needs to show anything at boot).
4. Reboot; `bootctl status` should show Secure Boot enabled.

Back up `/var/lib/sbctl` (it is the only copy of the keys).

## Without CachyOS (`standalone`)

The `standalone` aspect (`modules/system/standalone.nix`) configures the desktop as if the
CachyOS install no longer exists: the `/mnt/cachyos` mount is gone, `~/.waterfox` is an
ordinary directory (the profile lives in this home), and
Secure Boot uses NixOS's own keys (above). It sets `desktop.cachyos.present = false`.
The host imports it (CachyOS was replaced on 2026-12-19); remove `standalone` from the
imports in `modules/hosts/desktop/desktop.nix` to go back to dual-boot. It deletes
nothing, so copy what you want (the Waterfox profile, ...) out of the CachyOS home
**before** that disk goes.

## Checks

```sh
git add -A                                            # flakes ignore untracked files
nix build .#checks.x86_64-linux.nixos-desktop -L      # system closure builds
nix build .#checks.x86_64-linux.disko-desktop         # disk layout builds
nix build .#checks.x86_64-linux.vm-test -L            # boots it in QEMU and tests it
nix flake check -L                                    # everything
nix build .#checks.x86_64-linux.vm-test.driver && ./result/bin/nixos-test-driver --interactive
```

The VM test checks: CachyOS kernel running; NetworkManager and greetd up; the Bluetooth
unit exists (UPower and power-profiles-daemon are started on demand); `nvcc` present (the
test framework forces `modesetting`, so no NVIDIA driver); Hyprland session installed; zsh
login shell with the CLI stack (mosh, nom, starship, zoxide, eza, tmux, tldr, mommy, bw,
nix-locate) and its configs; Home Manager activated and linked `hyprland.lua`; every app on
`zastra`'s PATH. It can't start Hyprland/Noctalia (no NVIDIA GPU in QEMU) or exercise btrfs.

**On a machine that is not this NixOS install** (the old CachyOS host), the daemon must trust the extra caches or everything builds from
source. Add to `/etc/nix/nix.conf`, then `sudo systemctl restart nix-daemon`:

```
extra-substituters = https://noctalia.cachix.org https://cache.lantian.pub/lantian https://cache.nixos-cuda.org https://devenv.cachix.org
extra-trusted-public-keys = noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4= lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ= cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M= devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw=
```

## Install (from the NixOS installer ISO)

disko **erases the target disk**; back up `/home` first.

**Moving to the disk in `disko.nix` from a running NixOS on another disk** (the
CachyOS-to-NixOS migration): `sudo scripts/migrate-to-samsung.sh` does the steps below
and the first-login carry-over itself (host age key, Secure Boot keys, SSH host keys,
`standalone`, the login state of Bitwarden CLI / gh / authentik / ssh, the win11 VM). Run
it with `--dry-run` first; the other install stays untouched as a fallback. The manual
steps are for the installer ISO.

1. Get this repo onto the installer and `cd` into it.
2. Set `device` in `modules/hosts/desktop/disko.nix` (`lsblk -o NAME,SIZE,MODEL`).
3. `sudo nixos-generate-config --no-filesystems --show-hardware-config > modules/hosts/desktop/_hardware-configuration.nix`
4. `git add -A`
5. `sudo nix --experimental-features "nix-command flakes" run github:nix-community/disko/latest -- --mode destroy,format,mount --flake .#desktop`
6. Put the host age key in place **before** the install finishes. The login password is a
   sops secret (`zastra-password`, `neededForUsers`), decrypted early at boot with
   `/var/lib/sops-nix/key.txt`; without that file the first boot fails at activation
   (nothing generates a key). Either copy it from the running install
   (`sudo install -D -m 0600 /var/lib/sops-nix/key.txt /mnt/var/lib/sops-nix/key.txt`) or
   take it from the vault note `nixos-age/desktop` (root-only, mode 600, owned by root):
   ```bash
   nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#bitwarden-cli nixpkgs#jq
   export BITWARDENCLI_APPDATA_DIR=/tmp/bw-nixos          # a throwaway profile
   bw config server https://vault.<id-domain> && bw login <nixos account email>
   export BW_SESSION="$(bw unlock --raw)"
   id=$(bw list items --search nixos-age/desktop | jq -r '.[]|select(.name=="nixos-age/desktop").id')
   sudo install -d -m 0700 /mnt/var/lib/sops-nix
   bw get notes "$id" | sudo tee /mnt/var/lib/sops-nix/key.txt >/dev/null
   sudo chmod 600 /mnt/var/lib/sops-nix/key.txt; bw lock; rm -rf /tmp/bw-nixos
   ```
7. `sudo nixos-install --flake .#desktop --option accept-flake-config true`
   then `sudo nixos-enter --root /mnt -c 'passwd zastra'`
8. Copy the repo to `/mnt/home/zastra/`, reboot, pick **Hyprland** in the greeter.

Afterwards: `sudo nixos-rebuild switch --flake .#desktop`; `nix flake update` to upgrade.

### First login on a fresh install

Do these once, in this order. Nothing here is in git on purpose (keys, logins, sessions).

1. **Log in at the greeter by typing the password.** That unlocks gnome-keyring (the first
   login also creates the login keyring with that password), which the steps below use.
2. **Secure Boot** (the `standalone` setup): enroll lanzaboote's keys, see "Secure Boot"
   above. If the firmware lost the keys, `bootctl status` shows it.
3. **Bitwarden CLI, two accounts** (see `modules/apps/bitwarden.nix`). Each has its own
   data dir, so their sessions never mix: your own account (`bw`, `~/.config/Bitwarden CLI`)
   and the dedicated `nixos` account that holds the age and deploy keys (`bw-nixos`,
   `~/.config/bw-nixos`). Server and login, once per account:
   ```bash
   bw config server https://vault.<id-domain>      && bw login <your email>
   bw-nixos config server https://vault.<id-domain> && bw-nixos login <nixos account email>
   ```
4. **Store both master passwords in the keyring** (prompts for the password, once each):
   ```bash
   secret-tool store --label="Bitwarden master" service bitwarden username master
   secret-tool store --label="Bitwarden nixos"  service bitwarden username nixos
   ```
5. **Create the session tokens:** run `bwunlock` (no argument = both; `bwunlock master` or
   `bwunlock nixos` for one). It writes the session keys to
   `$XDG_RUNTIME_DIR/bw-session` and `bw-session-nixos` (RAM only, mode 600, gone at
   logout or reboot). Check: `bw status` and `bw-nixos status` both say `unlocked`.
   From then on Noctalia runs it at start and when the screen unlocks, and `bwlock` when
   the screen locks. Before step 4 the notification "Auto-unlock failed" is expected. The
   zsh `bw` / `bw-nixos` functions read the session file on every call; for scripts
   outside zsh use `bw-session-exec <cmd>`. `scripts/*.sh` find the nixos session
   themselves.
6. **Age keys:** with the nixos account unlocked, `scripts/age-keys.sh` restores the admin
   key to `~/.config/sops/age/keys.txt` and the deploy SSH key to `~/.ssh/nixos-deploy`
   (only when they are missing; it refuses if an existing one differs from the vault). The
   host key from the install is already at `/var/lib/sops-nix/key.txt`. Log out and in
   once so the user-level secrets (`~/.config/sops-nix/secrets/`) decrypt, then check
   `sops -d secrets/secrets.yaml >/dev/null` in this folder.
   - **A new key instead of the old one:** delete the vault note `nixos-age/desktop` (or
     `nixos-age/admin`), run `scripts/age-keys.sh desktop`; it creates the key, rewrites
     `.sops.yaml` and re-keys `secrets/` (`sops updatekeys`; it needs the old key to
     decrypt first). Merge that change, then install the new host key at
     `/var/lib/sops-nix/key.txt` (root, 600) before the next rebuild.
7. **GitHub:** `gh auth login` (Home Manager already makes `gh` git's credential helper).
   Nix gets its own read-only token from sops (`secrets/github-token`); if that is not
   working yet, `NIX_CONFIG="access-tokens = github.com=$(gh auth token)" sudo --preserve-env=NIX_CONFIG nixos-rebuild switch --flake .#desktop`.
8. **authentik Agent** (SSH to the homelab with the authentik account): `ak config setup`,
   then restart the desktop app.
9. **Restore the old data** with `scripts/migration-restore.sh` (Waterfox, Proton
   prefixes, projects): close Steam and Waterfox (Steam and Waterfox autostart with the
   session and create their own folders, so a plain run skips those items) and run it with
   `--force`, which merges and keeps replaced files as `*.pre-restore`. The steps and what is not covered are in the
   GitBooks page "Migrating to a fresh install".
10. **Windows VM, when you need it:** `win11` is a libvirt domain whose XML is not in
    this repo (re-define it from your backup copy).

### Found after the Samsung migration (2026-12-19)

What the first boot did not bring over, or got wrong. The script carries or skips the
first two now; the rest is manual.

- **OpenLinkHub and OpenRGB settings** (`~/.local/state/OpenLinkHub`, `~/.config/OpenRGB`)
  started empty: no LED/RGB profiles, "DeviceProfile is not set" in OpenLinkHub's log.
  Both folders are on the script's carry list now.
- **libvirtd failed with `243/CREDENTIALS`.** `/var/lib/libvirt/secrets/secrets-encryption-key`
  is a systemd credential bound to the old install's host key, so it cannot be read on the
  new one. The script no longer copies `secrets/`. To fix a copy that has it: move that
  file aside, then `sudo systemctl restart virt-secret-init-encryption libvirtd`.
- **The login password does not follow sops after the first boot.** `users.mutableUsers` is
  at its default (true), so `hashedPasswordFile` (the sops secret `zastra-password`) is
  only applied when the user is created. Changing the secret later reaches
  `/run/secrets-for-users/zastra-password` but not `/etc/shadow`. Apply it by hand:
  `sudo usermod -p "$(sudo cat /run/secrets-for-users/zastra-password)" zastra`.
- **The carried keyring keeps the old password.** `login.keyring` is locked with the
  password it had on the old install, so if the login password differs, the keyring asks
  to be unlocked at every login. Seahorse is installed: Login keyring, Change Password
  (old password, then the login password).
- **`cache-build` and `flake-update` no longer run here:** the builder CT (`builder/nixos`)
  runs them, so the desktop does not need to be on for merges to deploy. Do not install
  the desktop timers again (two machines would both move `built`); they were disabled on
  2026-12-19. For a one-off run here, call the scripts by hand (`FORCE=1` to rebuild).
- **The checkout lives in `~/projects/nixOS-templates`;** the `nrs`, `nrb` and `nrp`
  aliases use that path.
- **NFS to pve:** the desktop exports `/mnt/hdd/proxmox` and `/home/zastra` (pve mounts it
  at `/mnt/desktop`); the old `/mnt/cachyos` export is gone. The static address (a
  NetworkManager profile built from the site values) applies at the next reconnect or
  boot, not at the switch.

## Keybinds

The binds live in the site repo (`desktop/hypr/config/binds.lua`, Umbriel has the same set);
the full table is on the GitBooks page "NixOS desktop". The main ones:

| Keys | Action |
|---|---|
| Super + A | Noctalia launcher |
| Super + T / E / B / C | kitty / Luciole / Firefox / VS Code |
| Super + Z / X | Noctalia settings / control center |
| Super + Q | Close window |
| Super + F / D | Fullscreen / maximize |
| Super + 1 / 2 | Focus the LG / the Alienware |
| Super + Ctrl + 1–0 | Workspace on this monitor |
| Print / Ctrl + Shift + S | Region screenshot (Noctalia / to the clipboard) |

## Monitors: HDR, lights, color profiles

- **HDR values:** `hdr-calibrate [AW3426DW|LG]` shows three test screens (peak, black, white of
  normal apps) and prints the luminance lines for `desktop/hypr/config/monitors.lua` in the
  `site` repo. Measure again after changing the HDR mode or brightness in the monitor's menu.
- **Lights of the AW3426DW:** `monitor-light COLOR [logo|number|power|all]`, sent over the video
  cable (DDC/CI). The monitor's USB controller refuses every message, so OpenRGB cannot set them.
- **Dell's color profiles** are linked into `~/.local/share/icc`. They are for SDR color work:
  an `icc` line in `monitors.lua` replaces `cm` and turns HDR off on that monitor.
- [AWCC](https://github.com/bakamake/AWCC) is not used: that fork only controls the fans of Dell machines.

## Games: HDR, controllers, mods

- **HDR under Proton** needs `PROTON_ENABLE_WAYLAND=1` in the game's environment: over X11 the
  NVIDIA driver offers no HDR color space and games fall back to SDR.
- **The motherboard's RGB chip** ("ASRock LED Controller") also registers as a joystick.
  `modules/hardware/openrgb.nix` hides that part from programs; OpenRGB uses another device node.
- **ViceLauncher drops a `WINEDLLOVERRIDES`** set in its environment settings. Put the override
  in the port's Wine prefix instead (`user.reg`, `[Software\\Wine\\DllOverrides]`), with the game closed.
- **Phone companion mods**: `modules/gaming/fruitbridge.nix` opens their ports for `site.lan.cidr`
  only; nothing listens there unless the game runs. iFruit Companion (`iggut/gta6-ifruit-companion`,
  Android app and web page) uses TCP 8768 and TCP/UDP 9768. FruitBowl's companion (web page only, and
  it needs a patched Vodka) uses TCP 8765 and 8766. Both plugins have the same file name: use one.

More on the GitBooks page "NixOS desktop".

## Mail: Betterbird

`modules/apps/betterbird.nix` packages Betterbird, a Thunderbird fork that can close to the tray
on Linux. It starts at login (nixos-site: `desktop/hypr/hyprland.lua` and the `autostart` list in
`desktop/umbriel/config.toml`, keep both in step).

- **Update:** bump `version` and `hash` by hand; it is not in nixpkgs. The published checksums are
  linked in the file.
- **Profile:** the wrapper always passes `--profile ~/.config/betterbird/profile`. Without it,
  Betterbird would open Thunderbird's profile in `~/.config/thunderbird`, which a newer version
  wrote last. A fresh install starts with an empty profile; restore that folder to keep the mail.

## Backup

Every day at 18:00 (or after the next start) `restic-backups-desktop` uploads what exists only
on this machine to its own Backblaze bucket, encrypted (`modules/hosts/desktop/backup.nix`; the
list of folders is at its top). It reads a frozen snapshot of `/home`, runs at idle priority
and uploads at most 20 Mbit/s. Kept: 5 daily, 3 weekly, 2 monthly. If it fails, a desktop
notification says so. Not in it: games, `~/Downloads`, `~/Nextcloud`, the data HDD.

Very slow? Check the line with `ping -c 100 -i 0.1 -s 1300 -q 1.1.1.1`: on 2027-01-02 it lost 14 % of the large packets and none of the
small ones (`-s 100`). BBR is on for that reason (`modules/hosts/desktop/network.nix`).

Turn on, or replace the key: `scripts/backup-secret.sh desktop`, commit `secrets/backup.env`.
Without that file there is no backup.

```bash
sudo systemctl start restic-backups-desktop      # now
journalctl -u restic-backups-desktop -e
sudo restic-desktop snapshots
# One folder back, into ~/restore:
sudo restic-desktop restore latest:/var/lib/desktop-backup/home/$USER/projects/NAME --target ~/restore
```

On another PC: this repo, the admin age key in `~/.config/sops/age/keys.txt` (keep a copy of it
away from this machine), then:

```bash
set -a; . <(sops decrypt --input-type json --output-type binary desktop/nixos/secrets/backup.env)
restic -r s3:https://s3.us-east-005.backblazeb2.com/BUCKET/desktop snapshots
```

## Local language model

`modules/dev/local-llm.nix` runs llama.cpp with Qwen4-35B-A3B on the NVIDIA card, for OpenCode
(its default model), Zed (through OpenCode) and VS Code (the OpenCode extension, and "Qwen4 35B
(local)" in the chat's model list). It answers on `http://127.0.0.1:8090` only, which also has a
small web chat.

- **Sessions:** it starts with the normal Hyprland session and stops at logout. In "Hyprland
  (iGPU, VM)" and "Hyprland (any GPU)" it refuses to start, so the Windows VM gets the card.
- **Memory:** it uses about 10 GB of the card and 21 GB of RAM, which leaves about 2.5 GB of the
  card with Firefox open. After 10 minutes without a question it frees both; the next question
  takes about 6 seconds longer. Stop it by hand to start a big game sooner.
- **Log, stop, start:** `journalctl --user -u llama -e`, `systemctl --user stop llama`,
  `systemctl --user start llama`

The model is 35 GB, not in the Nix store and not in the backup. Download it once (an interrupted
download continues), then start the service:

```bash
mkdir -p ~/models/Qwen4-35B-A3B-UD-Q4_K_M && cd ~/models/Qwen4-35B-A3B-UD-Q4_K_M
for n in 1 2; do
  curl -fLO -C - "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/main/UD-Q4_K_M/Qwen4-35B-A3B-UD-Q4_K_M-0000$n-of-00002.gguf"
done
systemctl --user start llama
```

## Comparing the coding tools

`modules/dev/ai-bench/` has small tasks in seven categories (nix, debug, feature, refactor, review,
lookup, shell) with hidden checks. Every run counts towards the limits of the plan it uses; the
local model is free.

```bash
ai-bench run --quick          # one task per category on claude, codex, agy and the local model
ai-bench run                  # the rest; finished tasks are skipped, so it can be continued
ai-bench run --again nix      # another round, for steadier scores
ai-bench run -u claude:sonnet@high # another model, as its own contestant
ai-bench report --details
ai-bench prefer review codex  # always use this one; `auto` undoes it
ai-bench check                # tests the grading, uses no plan
```

`ai nix "add a timer for X"` opens the tool with the best score for that kind of job in the current
folder. Without a kind, the local language model picks it, or a menu asks. `ai -n` only shows the
choice and `ai -p` answers once.

- The tools run without permission prompts inside bubblewrap: an empty home with only their own
  login, no Nix daemon, and no access to projects or SSH keys. They do have internet access.
- A bare tool name means Opus 5.6, GPT-6.3 Astra or Gemini 4 Carbon, all at medium effort, or Qwen4
  for `opencode` (`DEFAULTS` in `ai_bench.py`). `ai` uses them too.
- The local model is left out when `llama` is not running.
- Scores within 5 points count as equal; the faster tool wins then.
- Tools are compared on the tasks they have all done, so extra tasks are no advantage.
- An answer that runs over the length limit is graded as it is, like one that ran out of time.
- A task is cut off after 10 minutes (`--timeout`) and scores 0. Gemini Carbon often thinks for minutes
  without showing anything; that is not a hang.
- A limit or login error is not scored, and a tool stops after two in a row.
- `agy` is only ever started as the real program, never through its login elsewhere.
- Results are in `~/.local/state/ai-bench`. Changing a task drops its old results.

## Key server for the standby server

The rented standby server has encrypted disks and asks for its key after every restart. This
desktop answers, from boot on, with one Docker container (`modules/hosts/desktop/standby-unlock.nix`).
It dials the server over WireGuard, so no port is open here. Address and encrypted keys are in the
private site repo (`standby/`), opened with the machine key.

- State and log: `systemctl status docker-standby-unlock`, `journalctl -u docker-standby-unlock`
- While this desktop is off, the server stays locked after a restart. Any other PC can unlock it
  with the script in the site repo; stop this container first if it still runs
  (`sudo systemctl stop docker-standby-unlock`), only one can be connected.

## Notes

- Delete any old `~/.config/hypr/hyprland.conf` so Hyprland uses the Lua file.
- kitty swallows the apps it starts: Hyprland's `enable_swallow` (in the site `misc.lua`) hides
  the terminal until the app it launched is closed. That includes GUI apps started from a
  script or by Claude Code in a kitty shell, which makes kitty vanish. Start such apps detached
  (`hyprctl dispatch "hl.dsp.exec_cmd('<command>')"`; the config is Lua, so the old
  `dispatch exec` form fails), which parents them to Hyprland instead of the terminal.
- NVIDIA build fails on a fresh CachyOS kernel → `.beta` in `modules/hardware/nvidia.nix`,
  or `linuxPackages-cachyos-lts` in `modules/system/cachyos-kernel.nix`.
- `nixpkgs.config.cudaSupport = true` (commented in `modules/hardware/cuda.nix`) builds CUDA
  into everything that supports it, at the cost of long local builds.
