# ESP + one btrfs partition with @, @home, @nix and @swap subvolumes.
# A plain function (the `_` prefix keeps import-tree off it), called by each
# host's disko.nix with that host's disk.
# !!! The disk at `device` is WIPED when disko runs. !!!
{
  device,
  swapSize ? "16G",
}: let
  btrfsOpts = [
    "compress=zstd"
    "noatime"
  ];
in {
  disko.devices.disk.main = {
    type = "disk";
    inherit device;
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = ["umask=0077"];
          };
        };

        root = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = ["-f"];
            subvolumes = {
              "@" = {
                mountpoint = "/";
                mountOptions = btrfsOpts;
              };
              "@home" = {
                mountpoint = "/home";
                mountOptions = btrfsOpts;
              };
              # Keeps the store out of root/home snapshots.
              "@nix" = {
                mountpoint = "/nix";
                mountOptions = btrfsOpts;
              };
              "@swap" = {
                mountpoint = "/.swapvol";
                swap.swapfile.size = swapSize;
              };
            };
          };
        };
      };
    };
  };

  # Monthly checksum scrub catches silent corruption early.
  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = ["/"];
  };
}
