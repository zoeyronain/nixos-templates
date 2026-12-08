# Generated on the VM with:
#   sudo nixos-generate-config --no-filesystems --show-hardware-config
# --no-filesystems: disko.nix declares every mount and swap already.
{modulesPath, ...}: {
  imports = [(modulesPath + "/profiles/qemu-guest.nix")];

  boot.initrd.availableKernelModules = [
    "virtio_pci"
    "ahci"
    "sr_mod"
    "virtio_blk"
  ];
  boot.initrd.kernelModules = [];
  boot.kernelModules = ["kvm-amd"];
  boot.extraModulePackages = [];
}
