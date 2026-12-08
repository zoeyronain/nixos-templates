# NixOS desktop (dendritic)

NixOS unstable · flake-parts · import-tree · Home Manager · disko/btrfs · Hyprland (Lua) +
Noctalia · CachyOS kernel · NVIDIA open + CUDA · Steam/Lutris.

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
| `desktop` | Hyprland, Noctalia, greetd, Sunshine, PipeWire, fonts, kitty, Nautilus, Firefox, Vesktop, Telegram, Krita |
| `nvidia` | NVIDIA open driver, VA-API, CUDA toolkit + cache |
| `gaming` | Steam (Proton-GE, gamescope), gamemode, MangoHud, Prism Launcher, Lutris, protonup-rs |
| `vfio` | GPU passthrough to a Windows VM: AMD IOMMU, vfio modules, libvirt + virt-manager, OVMF, swtpm |
| `dev` | VS Code, Antigravity, Claude Code, oh-my-pi, Termius, Unity Hub, devenv + direnv |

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

### Layout

```
flake.nix                    inputs only; outputs = import-tree ./modules
modules/
  lib/                       the plumbing above
  system/                    base aspect
  desktop/                   desktop aspect (+ hypr/ Lua config, noctalia/ settings)
  apps/                      desktop apps
  dev/  gaming/  hardware/   dev / gaming / nvidia aspects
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
2. The host desktop runs on the Radeon 610M iGPU (`71:00.0`, `vfio.igpuPciAddress`): the
   `amdgpu` aspect is on, `/dev/dri/igpu` is a udev symlink to it, and `AQ_DRM_DEVICES`
   points Hyprland there, with GL/VA-API defaulting to Mesa. **Plug the monitor(s) into the
   motherboard outputs**, not the NVIDIA card. To run a host program on the NVIDIA card use
   `nvidia-offload <program>` (CUDA needs nothing); close it before starting the VM.
3. In virt-manager create the VM named `win11` (UEFI firmware, TPM 2.0 emulated, Windows
   ISO + virtio-win ISO), then **Add Hardware > PCI Host Device** for the GPU and its
   audio function (leave them managed). On this machine: the RTX 4080 SUPER at `01:00.0`
   (`10de:2702`) and its HDMI audio at `01:00.1` (`10de:22bb`, bound to `snd_hda_intel`
   on the host; libvirt moves both). Plug a monitor into the NVIDIA card. Also add
   the USB controller `71:00.4` (`1022:15b7`, its own group 33, buses usb5/usb6) as a PCI
   host device. It is the Windows mouse port: plug the G903's **cable** into a port on it
   (currently usb5) and the mouse works in Windows (wired) while the VM runs; unplug the
   cable and it falls back to its LIGHTSPEED receiver on NixOS. The **receiver stays on the
   host**, in a port that is *not* on `71:00.4` (it would go to the VM with the controller);
   same for the keyboard receiver (`046d:c539`) on `0b:00.0`, which must not be passed.
   `71:00.3` (empty ports) and `72:00.0` (LED controller) are also free to pass.
4. USB devices (`vfio.usbDevices`, default: the Valve Index `28de:2300` headset, `28de:2102`
   radio/mic, `28de:2613`, `28de:2400` camera) are passed automatically while the VM runs:
   at VM start and whenever one is plugged in or re-enumerates, udev starts
   `vfio-usb-attach@<dev>`, which attaches it to `win11` with `virsh` (each device on its own,
   so the two `2102` units both go; hubs are skipped, only what is behind them is passed).
   Nothing to add in virt-manager. If the headset isn't seen in Windows:
   `journalctl -u 'vfio-usb-attach@*'`. Devices return to the host when the VM stops.
   Why not a whole controller: the Index sits on `0b:00.0` (group 22, buses 8 and 9), which
   also carries the host's keyboard receiver, webcam, USB audio and dongles. For the lowest
   latency, plug the Index into the ASMedia ASM4242 ports instead (`6f:00.0` / `70:00.0`,
   groups 27 and 28, nothing on them now), add that controller as a PCI host device, and empty
   `vfio.usbDevices`.
5. Start the VM; stop it and the card returns to the host. If the start fails with
   "device busy", something still holds the card: `fuser -v /dev/nvidia*`.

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

1. Your key: `age-keygen -o ~/.config/sops/age/keys.txt`, then put the output of
   `age-keygen -y ~/.config/sops/age/keys.txt` in `.sops.yaml` as `&zastra`.
2. The desktop's key is made ahead of the install so secrets decrypt on first boot:
   `age-keygen -o ~/.config/sops/hosts/desktop/var/lib/sops-nix/key.txt`, its
   `age-keygen -y` output → `&desktop` in `.sops.yaml`. Install with
   `nixos-anywhere --extra-files ~/.config/sops/hosts/desktop …` so it lands in
   `/var/lib/sops-nix/key.txt`. Keep that file backed up; it's the only copy off the machine.
3. `sops secrets/secrets.yaml` to create/edit, then `git add secrets/secrets.yaml`.
4. Declare secrets in the feature that uses them:
   ```nix
   flake.modules.nixos.base.sops.secrets."wifi/home" = { };        # → /run/secrets/wifi/home
   flake.modules.homeManager.dev.sops.secrets.github-token = { };  # → ~/.config/sops-nix/secrets/github-token
   ```

Never commit `keys.txt`; only the encrypted YAML and `.sops.yaml` go in git.

## Checks

```sh
git add -A                                            # flakes ignore untracked files
nix build .#checks.x86_64-linux.nixos-desktop -L      # system closure builds
nix build .#checks.x86_64-linux.disko-desktop         # disk layout builds
nix build .#checks.x86_64-linux.vm-test -L            # boots it in QEMU and tests it
nix flake check -L                                    # everything
nix build .#checks.x86_64-linux.vm-test.driver && ./result/bin/nixos-test-driver --interactive
```

The VM test checks: CachyOS kernel running; NetworkManager, greetd, Bluetooth, UPower and
power-profiles-daemon up; NVIDIA open module, `nvidia-smi` and `nvcc` present; Hyprland
session installed; Home Manager activated and linked `hyprland.lua`; every app on
`zastra`'s PATH. It can't start Hyprland/Noctalia (no NVIDIA GPU in QEMU) or exercise btrfs.

**On the Arch host**, the daemon must trust the extra caches or everything builds from
source. Add to `/etc/nix/nix.conf`, then `sudo systemctl restart nix-daemon`:

```
extra-substituters = https://noctalia.cachix.org https://cache.lantian.pub/lantian https://cache.nixos-cuda.org https://devenv.cachix.org
extra-trusted-public-keys = noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4= lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ= cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M= devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw=
```

## Install (from the NixOS installer ISO)

disko **erases the target disk**; back up `/home` first.

1. Get this repo onto the installer and `cd` into it.
2. Set `device` in `modules/hosts/desktop/disko.nix` (`lsblk -o NAME,SIZE,MODEL`).
3. `sudo nixos-generate-config --no-filesystems --show-hardware-config > modules/hosts/desktop/_hardware-configuration.nix`
4. `git add -A`
5. `sudo nix --experimental-features "nix-command flakes" run github:nix-community/disko/latest -- --mode destroy,format,mount --flake .#desktop`
6. `sudo nixos-install --flake .#desktop --option accept-flake-config true`
   then `sudo nixos-enter --root /mnt -c 'passwd zastra'`
7. Copy the repo to `/mnt/home/zastra/`, reboot, pick **Hyprland** in tuigreet.

Afterwards: `sudo nixos-rebuild switch --flake .#desktop`; `nix flake update` to upgrade.

## Keybinds

| Keys | Action |
|---|---|
| Super + Space | Noctalia launcher |
| Super + S / Super + , | Control center / Noctalia settings |
| Super + Return / E / B | kitty / Nautilus / Firefox |
| Super + Q | Close window |
| Super + V / F / M | Float / fullscreen / maximize |
| Super + 1–0, Super + Shift + 1–0 | Switch / move to workspace |
| Super + Shift + M | Exit Hyprland |
| Print | Region screenshot to clipboard |

## Notes

- Delete any old `~/.config/hypr/hyprland.conf` so Hyprland uses the Lua file.
- NVIDIA build fails on a fresh CachyOS kernel → `.beta` in `modules/hardware/nvidia.nix`,
  or `linuxPackages-cachyos-lts` in `modules/system/cachyos-kernel.nix`.
- `nixpkgs.config.cudaSupport = true` (commented in `modules/hardware/cuda.nix`) builds CUDA
  into everything that supports it, at the cost of long local builds.
