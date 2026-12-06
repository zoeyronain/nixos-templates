# Proxmox QEMU VM (VM 812 "amp" on pve), built as a VMA with
#   nix build .#nixosConfigurations.amp.config.system.build.VMA
# and restored with `qmrestore`. The proxmox-image module supplies the root
# filesystem (label "nixos", grown to the disk on boot), the ESP, systemd-boot
# via GRUB EFI, and the QEMU guest agent.
#
# Set in `qm config 812` after the restore (not here): tags mcp-managed;nixos,
# cpu host, the 512G virtio0 size (`qm resize`), onboot.
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-image.nix") ];

  proxmox = {
    qemuConf = {
      name = "amp";
      bios = "ovmf";
      cores = 8;
      memory = 16384; # raised on the VM: 32768 at cutover, 49152 (balloon 49152) since 2026-12-05
      net0 = "virtio=00:00:00:00:00:00,bridge=vmbr0";
    };
    # Static network below, no cloud-init drive.
    cloudInit.enable = false;
  };
  virtualisation.diskSize = "auto";

  nixpkgs.hostPlatform = "x86_64-linux";
}
