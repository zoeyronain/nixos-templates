#!/usr/bin/env bash
# Install NixOS onto the Samsung 990 EVO (the old CachyOS disk) FROM the running NixOS on
# the WD disk, and do everything that can be done from nixos-enter, so the first boot is
# a login and little else. The WD install is not touched: it stays as a fallback.
#
#   sudo scripts/migrate-to-samsung.sh [options]
#
#   --dry-run             run every check, print the plan, change nothing
#   --hdd DIR             where migration-backup.sh put its copy (default /mnt/hdd)
#   --skip-backup-check   do not require a migration-backup-* folder on --hdd
#   --also PATH           carry one more path of your home (relative to $HOME), repeatable
#   --no-vm               do not carry the win11 libvirt VM (disk image, nvram, XML)
#   --set-password        also set the login password with passwd inside nixos-enter
#                         (normally not needed: the password is a sops secret)
#   --skip-wipe           the Samsung is already formatted and mounted at /mnt (a rerun
#                         after nixos-install failed, e.g. no network); skips the wipe
#   --keep-mounted        leave /mnt mounted at the end
#
# Needs, before it starts (it checks all of this):
#   - migration-backup.sh has run (Waterfox, Vesktop, Steam closed) and the copy is on --hdd
#   - /var/lib/sops-nix/key.txt on this machine decrypts secrets/secrets.yaml
#   - /var/lib/sbctl holds the Secure Boot keys the firmware already trusts
#
# What it does, in order:
#   1. checks (target disk is not the running system, nothing on it is in use, key works)
#   2. types-to-confirm, then stops the /mnt/cachyos NFS export + unmounts the disk
#   3. disko: destroy, format and mount the disk at /mnt (the layout in the flake)
#   4. into /mnt: sops host key, Secure Boot keys (/var/lib/sbctl), SSH host keys,
#      authentik agent state, the win11 VM, a copy of this repo with `standalone` enabled
#   5. nixos-install --flake
#   6. carry over login state and files (ssh keys, age keys, Bitwarden CLI data, keyring,
#      gh, authentik, Claude, Nextcloud, ...) into /mnt/home/<user>
#   7. nixos-enter: ownership and modes, key checks, sbctl verify, EFI entries
#
# The repo copy (used for disko and for nixos-install) gets two uncommitted changes:
# `standalone` enabled (no CachyOS mount or NFS export, own Secure Boot setup) and the disk
# named "samsung" (partition labels disk-samsung-*, so they never clash with the WD disk's
# disk-main-*). Commit them from the new install, or the next `nrs` would switch them back.
# Do NOT commit them while the WD install is still in use: it is built from the same
# files and would then look for disk-samsung-* and fail to boot.
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }
say() { echo; echo "==> $*"; }
warn() { echo "warning: $*" >&2; }

dry=0 skip_wipe=0 skip_backup_check=0 carry_vm=1 set_password=0 keep_mounted=0
hdd=/mnt/hdd
extra=()
while [ $# -gt 0 ]; do
  arg=$1; shift
  case "$arg" in
    --dry-run) dry=1 ;;
    --skip-wipe) skip_wipe=1 ;;
    --skip-backup-check) skip_backup_check=1 ;;
    --no-vm) carry_vm=0 ;;
    --set-password) set_password=1 ;;
    --keep-mounted) keep_mounted=1 ;;
    --hdd) [ $# -gt 0 ] || die "--hdd needs a folder"; hdd=$1; shift ;;
    --also) [ $# -gt 0 ] || die "--also needs a path"; extra+=("$1"); shift ;;
    -h|--help) sed -n '2,/^set -euo/{/^set -euo/!p}' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option: $arg" ;;
  esac
done

# --- root, and who the user is -------------------------------------------------------
if [ "$(id -u)" != 0 ]; then
  exec sudo --preserve-env=NIX_CONFIG "$0" "$@"
fi
user=${SUDO_USER:-}
{ [ -n "$user" ] && [ "$user" != root ]; } || die "run it with sudo from your own user, not as root"
uhome=$(getent passwd "$user" | cut -d: -f6)
[ -d "$uhome" ] || die "no home folder for $user"

here=$(cd "$(dirname "$0")" && pwd -P)
nixos_dir=$(cd "$here/.." && pwd -P)            # desktop/nixos
repo=$(git -C "$nixos_dir" rev-parse --show-toplevel 2>/dev/null) || die "$nixos_dir is not in a git repo"
rel=${nixos_dir#"$repo"/}                        # desktop/nixos
host=desktop

as_user() { sudo -u "$user" -H "$@"; }
nix_u() { as_user nix --extra-experimental-features 'nix-command flakes' --accept-flake-config "$@"; }
flake_dir=$nixos_dir   # becomes the staged copy below
flake_attr() { echo "$flake_dir#nixosConfigurations.$host.config.$1"; }

for c in nix rsync lsblk findmnt sops age-keygen nixos-install nixos-enter git; do
  command -v "$c" >/dev/null || die "$c is not installed"
done

# --- what gets carried from the home folder (relative to it) -------------------------
carry=(
  .ssh                      # your keys + ~/.ssh/nixos-deploy
  .config/sops              # admin age key
  .config/bw-nixos          # Bitwarden CLI, nixos account (logged in already)
  ".config/Bitwarden CLI"   # Bitwarden CLI, your account
  .local/share/keyrings     # gnome-keyring: holds the two bw master passwords
  .config/gh                # GitHub CLI login
  .config/authentik         # authentik agent
  .claude .claude.json
  Nextcloud Wallpapers steamvr
  .local/share/fonts        # Input (licensed, not in nixpkgs), copied from CachyOS
  .local/state/OpenLinkHub  # Corsair LED/RGB/profile settings per device
  .config/OpenRGB           # OpenRGB settings and profiles
)
shopt -s nullglob
for f in "$uhome"/win11-vm-backup-*.xml; do carry+=("$(basename "$f")"); done
shopt -u nullglob
carry+=("${extra[@]}")

# --- 1. checks (read-only) -----------------------------------------------------------
say "Checks"

# The copy of the repo that disko AND nixos-install both use, with the two changes this
# install needs (kept out of the repo on purpose: the WD install is built from the same
# files and must keep mounting its own partitions):
#   - `standalone`: no CachyOS mount or NFS export, own Secure Boot setup;
#   - disk name "samsung": partitions are labelled disk-samsung-ESP / -root, because the WD
#     disk already has disk-main-* and fstab mounts by label (two disks with one label can
#     make the boot mount the wrong one).
stage=$(as_user mktemp -d /tmp/migrate-stage.XXXXXX)
trap 'rm -rf "$stage"' EXIT
as_user rsync -a --exclude result --exclude '.direnv' "$repo/" "$stage/"
flake_dir="$stage/$rel"
desk="$flake_dir/modules/hosts/desktop/desktop.nix"
disko_nix="$flake_dir/modules/hosts/desktop/disko.nix"
if grep -qE '^[[:space:]]*# standalone$' "$desk"; then
  as_user sed -i -E 's/^([[:space:]]*)# standalone$/\1standalone/' "$desk"
  echo "config : standalone enabled in the install copy"
elif grep -qE '^[[:space:]]*standalone$' "$desk"; then
  echo "config : standalone is already enabled"
else
  die "cannot find the 'standalone' line in $desk"
fi
if grep -q '_btrfs-disk.nix {[^}]*name = ' "$disko_nix"; then
  echo "config : the disk already has a name in disko.nix"
else
  as_user sed -i 's|_btrfs-disk.nix {device|_btrfs-disk.nix {name = "samsung"; device|' "$disko_nix"
  grep -q '_btrfs-disk.nix {name = "samsung"' "$disko_nix" || die "could not set the disk name in $disko_nix"
  echo "config : disk named 'samsung' in the install copy"
fi
grep -q 'name ? "main"' "$flake_dir/modules/hosts/_btrfs-disk.nix" ||
  die "_btrfs-disk.nix has no 'name' argument: update the repo first"
[ "$(as_user git -C "$stage" status --porcelain | wc -l)" -gt 0 ] && as_user git -C "$stage" diff --stat

# the disk disko will wipe, from the flake itself
dev_cfg=$(nix_u eval --raw "$(flake_attr disko.devices.disk)" \
  --apply 'd: (builtins.head (builtins.attrValues d)).device') || die "cannot read the disk from the flake"
dev=$(readlink -f "$dev_cfg")
[ -b "$dev" ] || die "$dev_cfg does not exist (is the Samsung plugged in?)"
[ "$(lsblk -dno TYPE "$dev")" = disk ] || die "$dev is not a whole disk"

src_disk() { # <path> -> /dev/<whole disk> the path lives on
  local s
  s=$(findmnt -no SOURCE --target "$1" | sed 's/\[.*//')
  echo "/dev/$(lsblk -no PKNAME "$s" | head -1)"
}
[ "$(src_disk /)" != "$dev" ] || die "the running system (/) is on $dev; boot the other install"
[ "$(src_disk /boot)" != "$dev" ] || die "the running /boot is on $dev; boot the other install"
swapon --show=NAME --noheadings | grep -q "^$dev" && die "swap is active on $dev"

echo "target : $dev_cfg"
echo "         -> $dev  $(lsblk -dno MODEL,SIZE,SERIAL "$dev")"
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$dev"

if [ "$skip_wipe" = 1 ]; then
  findmnt -rn /mnt >/dev/null || die "--skip-wipe: nothing is mounted at /mnt"
  findmnt -rno SOURCE /mnt | grep -q "^$dev" || die "--skip-wipe: /mnt is not on $dev"
else
  findmnt -rn /mnt >/dev/null && die "/mnt is already mounted; unmount it first (or --skip-wipe)"
  # only /mnt/cachyos may be mounted from the target disk
  while read -r target source; do
    case "$source" in "$dev"*) [ "$target" = /mnt/cachyos ] || die "$source is mounted at $target; unmount it first" ;; esac
  done < <(findmnt -rno TARGET,SOURCE)
fi

for app in waterfox vesktop steam; do
  if pgrep -u "$user" -x "$app" >/dev/null || pgrep -u "$user" -f "/$app" >/dev/null; then
    die "$app is running; close it (its data is on the disk being wiped)"
  fi
done
if command -v fuser >/dev/null && mountpoint -q /mnt/cachyos && fuser -vm /mnt/cachyos 2>&1 | grep -q .; then
  fuser -vm /mnt/cachyos >&2 || true
  die "something still uses /mnt/cachyos (listed above)"
fi
if command -v virsh >/dev/null && [ -n "$(virsh list --state-running --name 2>/dev/null)" ]; then
  die "a libvirt VM is running; shut it down first"
fi

# backup of the CachyOS home
backup=$(find "$hdd" -maxdepth 1 -type d -name 'migration-backup-*' 2>/dev/null | sort | tail -1 || true)
if [ -n "$backup" ]; then
  echo "backup : $backup"
  found=0
  for i in .waterfox .config/vesktop .config/Vencord .local/share/Steam/steamapps/compatdata projects; do
    if [ -d "$backup/$i" ]; then found=$((found + 1)); else warn "not in the backup: $i"; fi
  done
  [ "$found" -gt 0 ] || [ "$skip_backup_check" = 1 ] || die "$backup holds none of the expected folders"
elif [ "$skip_backup_check" = 1 ]; then
  warn "no migration-backup-* on $hdd (--skip-backup-check)"
else
  die "no migration-backup-* folder on $hdd: run migration-backup.sh first (or --skip-backup-check)"
fi

# unpushed work in the WD home is gone with it only if you do not carry it
for d in "$uhome"/projects/*/ "$uhome"/projects/nixOS-templates/; do
  [ -d "$d/.git" ] || continue
  if [ -n "$(as_user git -C "$d" status --porcelain 2>/dev/null)" ]; then warn "uncommitted changes in $d"; fi
  if [ -n "$(as_user git -C "$d" log --oneline '@{u}..' 2>/dev/null)" ]; then warn "unpushed commits in $d"; fi
done

# keys that must work before anything is erased
key=/var/lib/sops-nix/key.txt
[ -s "$key" ] || die "$key is missing: nothing would decrypt on the new install"
SOPS_AGE_KEY_FILE=$key sops -d "$nixos_dir/secrets/secrets.yaml" >/dev/null 2>&1 ||
  die "$key does not decrypt secrets/secrets.yaml"
echo "sops   : host key decrypts secrets/secrets.yaml"
[ -d /var/lib/sbctl/keys ] || die "/var/lib/sbctl/keys is missing: Secure Boot would need re-enrolling"
echo "sbctl  : $(find /var/lib/sbctl/keys -type f | wc -l) key files"

echo "carry  : ${#carry[@]} home paths$([ "$carry_vm" = 1 ] && echo ', the win11 VM')"
for p in "${carry[@]}"; do [ -e "$uhome/$p" ] || warn "not found, skipped: ~/$p"; done

# --- 2. plan + confirm ---------------------------------------------------------------
say "Plan"
cat <<EOF
ERASE   $dev ($(lsblk -dno MODEL "$dev"), serial $(lsblk -dno SERIAL "$dev")) : destroy, format, mount at /mnt
KEEP    this install on $(src_disk /) and everything under /mnt/hdd untouched
THEN    host key + Secure Boot keys + SSH host keys -> /mnt, install from a copy of the repo,
        carry login state, fix ownership and modes inside nixos-enter
EOF
if [ "$dry" = 1 ]; then
  say "Dry run: nothing was changed"
  exit 0
fi
if [ "$skip_wipe" = 0 ]; then
  nvme=${dev#/dev/}
  read -r -p "This ERASES $dev. Type 'wipe $nvme' to continue: " answer
  [ "$answer" = "wipe $nvme" ] || die "not confirmed"
fi

# --- 3. wipe + mount -----------------------------------------------------------------
if [ "$skip_wipe" = 0 ]; then
  say "Stopping the /mnt/cachyos NFS export and unmounting the disk"
  if command -v exportfs >/dev/null; then
    # `exportfs -v` puts the client on the path's line, or on the next one if the path is long
    exportfs -v | awk '/^\/mnt\/cachyos/ { if (NF >= 2) print $2; else p = 1; next } p && NF { print $1; p = 0 }' |
      sed 's/(.*//' | sort -u |
      while read -r client; do exportfs -u "$client:/mnt/cachyos" || true; done
  fi
  mountpoint -q /mnt/cachyos && umount -R /mnt/cachyos

  say "disko: destroy, format, mount"
  script=$(nix_u build --no-link --print-out-paths "$(flake_attr system.build.destroyFormatMount)")
  [ -x "$script/bin/disko-destroy-format-mount" ] || die "no disko-destroy-format-mount in $script"
  "$script/bin/disko-destroy-format-mount"
fi
findmnt -rn /mnt >/dev/null || die "/mnt is not mounted after disko"
# the new partitions must NOT carry the WD disk's labels
if lsblk -nro PARTLABEL "$dev" | grep -q '^disk-main-'; then
  die "$dev has disk-main-* partition labels, the same as the WD disk: fstab could mount the wrong disk"
fi
lsblk -nro PARTLABEL "$dev" | grep -q '^disk-samsung-root$' || die "$dev has no disk-samsung-root partition"
echo "labels : $(lsblk -nro PARTLABEL "$dev" | grep . | tr '\n' ' ')"
[ -d /mnt/boot ] && [ -d /mnt/home ] || die "/mnt/boot or /mnt/home is missing: the layout did not mount"

# --- 4. state that must be on the disk before the install ----------------------------
say "Host key, Secure Boot keys, SSH host keys"
install -d -m 0755 /mnt/var/lib/sops-nix
install -m 0600 -o root -g root "$key" /mnt/var/lib/sops-nix/key.txt
install -d -m 0755 /mnt/var/lib
cp -a /var/lib/sbctl /mnt/var/lib/
install -d -m 0755 /mnt/etc/ssh
for f in /etc/ssh/ssh_host_*; do cp -a "$f" /mnt/etc/ssh/; done
if [ -d /etc/authentik/domains ] && [ -n "$(ls -A /etc/authentik/domains 2>/dev/null)" ]; then
  install -d -m 0755 /mnt/etc/authentik
  cp -a /etc/authentik/domains /mnt/etc/authentik/
fi

if [ "$carry_vm" = 1 ] && [ -d /var/lib/libvirt ]; then
  say "win11 VM: disk image (sparse), nvram, XML"
  install -d -m 0755 /mnt/var/lib/libvirt
  # secrets/ holds a systemd credential encrypted to this install's host key; it cannot
  # be decrypted on the new one (libvirtd then fails with 243/CREDENTIALS). Leave it
  # out so libvirt creates a fresh one.
  rsync -aHAXS --info=progress2 --exclude=/secrets/ /var/lib/libvirt/ /mnt/var/lib/libvirt/
  if [ -d /etc/libvirt/qemu ]; then
    install -d -m 0755 /mnt/etc/libvirt
    rsync -aHAX /etc/libvirt/qemu/ /mnt/etc/libvirt/qemu/
  fi
fi

say "Repo copy to install from"
inst="/mnt/home/$user/projects/nixOS-templates"
install -d -m 0755 "/mnt/home/$user" "/mnt/home/$user/projects"
rsync -aHAX --chown=root:root "$stage/" "$inst/"
git -C "$inst" diff --stat || true

# --- 5. install ----------------------------------------------------------------------
say "nixos-install"
nixos-install --root /mnt --no-root-passwd \
  --flake "$inst/$rel#$host" --option accept-flake-config true

# --- 6. carry login state and files --------------------------------------------------
say "Carrying files into /mnt/home/$user"
present=()
for p in "${carry[@]}"; do [ -e "$uhome/$p" ] && present+=("$p"); done
(cd "$uhome" && rsync -aHAXRS -- "${present[@]}" "/mnt/home/$user/")

# --- 7. nixos-enter: ownership, modes, checks ----------------------------------------
say "nixos-enter: ownership, modes, checks"
nixos-enter --root /mnt -c "
set -e
chown -R $user: /home/$user
chmod 700 /home/$user/.ssh 2>/dev/null || true
chmod 600 /home/$user/.ssh/id_* /home/$user/.ssh/nixos-deploy 2>/dev/null || true
chmod 700 /home/$user/.local/share/keyrings 2>/dev/null || true
chown root:root /var/lib/sops-nix/key.txt; chmod 600 /var/lib/sops-nix/key.txt
chown -R root:root /var/lib/sbctl
chmod 600 /etc/ssh/ssh_host_*_key
echo 'user      :' \$(id $user)
echo 'sops key  :' \$(stat -c '%U:%G %a' /var/lib/sops-nix/key.txt)
echo 'ssh keys  :' \$(ls /etc/ssh/ssh_host_*_key | wc -l)
sbctl verify 2>&1 | head -20 || true
"
if [ "$set_password" = 1 ]; then
  nixos-enter --root /mnt -c "passwd $user"
fi

# host key still decrypts, now from the new disk
SOPS_AGE_KEY_FILE=/mnt/var/lib/sops-nix/key.txt sops -d "$inst/$rel/secrets/secrets.yaml" >/dev/null 2>&1 ||
  warn "the copied host key does NOT decrypt secrets.yaml"

say "Boot entries"
if command -v efibootmgr >/dev/null; then efibootmgr || true; else bootctl --esp-path=/mnt/boot list 2>/dev/null || true; fi

if [ "$keep_mounted" = 0 ]; then
  say "Unmounting"
  swapoff /mnt/.swapvol/swapfile 2>/dev/null || true
  sync
  umount -R /mnt
fi

cat <<EOF

Done. Next:
  1. Reboot and pick the NixOS entry on the Samsung (firmware boot menu if it is not first).
     This WD install stays bootable as a fallback.
  2. At the greeter TYPE the password (it unlocks the keyring), pick Hyprland.
  3. Run: bwunlock ; bw status ; bw-nixos status   (both must say unlocked)
  4. Restore the CachyOS data: scripts/migration-restore.sh $hdd   (Steam, Waterfox and
     Vesktop opened and closed once first)
  5. In ~/projects/nixOS-templates: git diff shows 'standalone' and the disk name 'samsung'; commit
     them on a branch and open the PR, or the next nrs would turn them off again (only once
     the WD install is retired: it is built from the same files).
  6. Not carried, on purpose: projects (restored from the CachyOS backup) and anything
     else under $uhome. This install's home is still on the WD disk.
EOF
