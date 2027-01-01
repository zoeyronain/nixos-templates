# Disk layout for installing a VM template (amp, fluxer) with nixos-anywhere (scripts/install-vm.sh).
#
# It recreates exactly what the Proxmox image module mounts (hosts/*/hardware-
# configuration.nix): a GPT disk with an EFI system partition labelled "ESP" and an
# ext4 root labelled "nixos". disko.enableConfig = false keeps those by-label mounts
# as the source of truth, so this file only provides the partitioning script.
#
# The device below is a placeholder: install-vm.sh always passes the real one
# (`--disk main /dev/disk/by-id/...`) after you have confirmed it.
{lib, ...}: {
  disko.enableConfig = false;
  disko.devices.disk.main = {
    type = "disk";
    device = lib.mkDefault "/dev/disk/by-id/CHOOSE-AT-INSTALL";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "512M";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            extraArgs = [
              "-n"
              "ESP"
            ];
            mountpoint = "/boot";
            mountOptions = ["umask=0077"];
          };
        };
        root = {
          size = "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            extraArgs = [
              "-L"
              "nixos"
            ];
            mountpoint = "/";
          };
        };
      };
    };
  };
}
