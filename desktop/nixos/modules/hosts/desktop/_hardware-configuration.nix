# GENERIC STUB — enough to evaluate/build (e.g. on the Arch host), but
# regenerate on the real machine before installing:
#
#   sudo nixos-generate-config --no-filesystems --show-hardware-config > modules/hosts/desktop/_hardware-configuration.nix
#
# --no-filesystems: disko.nix declares every mount and swap already.
{
  lib,
  modulesPath,
  ...
}: {
  imports = [(modulesPath + "/installer/scan/not-detected.nix")];

  boot.initrd.availableKernelModules = [
    "nvme"
    "xhci_pci"
    "ahci"
    "usbhid"
    "usb_storage"
    "sd_mod"
  ];
  boot.kernelModules = [
    "kvm-amd"
    "kvm-intel"
  ];

  hardware.enableRedistributableFirmware = true;
  hardware.cpu.amd.updateMicrocode = lib.mkDefault true;
  hardware.cpu.intel.updateMicrocode = lib.mkDefault true;
}
