# Proxmox VM image (NOT deployed yet: no VMID assigned). Build it as a VMA:
#   nix build .#nixosConfigurations.incus.config.system.build.VMA
# and restore it with qmrestore when wanted (see README). A VM rather than an LXC:
# Incus runs its own containers and VMs, which needs a real kernel + /dev/kvm.
{ modulesPath, ... }:
{
  imports = [ (modulesPath + "/virtualisation/proxmox-image.nix") ];

  proxmox = {
    qemuConf = {
      name = "incus";
      bios = "ovmf";
      cores = 4;
      memory = 8192;
      # Zero MAC in the image: set a real one when importing (see README).
      net0 = "virtio=00:00:00:00:00:00,bridge=vmbr0";
    };
    # Nested virtualisation: Incus VMs need the host CPU's VMX/SVM flags.
    qemuExtraConf.cpu = "host";
    cloudInit.enable = false;
  };

  virtualisation.diskSize = "auto";
  nixpkgs.hostPlatform = "x86_64-linux";
}
