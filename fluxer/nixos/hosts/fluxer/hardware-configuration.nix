# Proxmox VM (VMID 813), built as a VMA:
#   nix build .#nixosConfigurations.fluxer.config.system.build.VMA
# then restored with qmrestore (see README). After restore: drop the ide2
# cloud-init drive, add efidisk0, set boot order, resize scsi0 to 96G.
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-image.nix") ];

  proxmox = {
    qemuConf = {
      name = "fluxer";
      bios = "ovmf";
      cores = 8;
      memory = 12288;
      net0 = "virtio=00:00:00:00:00:00,bridge=vmbr0";
    };
    cloudInit.enable = false;
  };

  virtualisation.diskSize = "auto";
  nixpkgs.hostPlatform = "x86_64-linux";
}
