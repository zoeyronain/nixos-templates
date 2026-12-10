# Extra disks under /mnt, all nofail so boot never waits on them. /mnt/cachyos is lazy
# (automount); the other two mount at boot, because a file manager that sees the
# automount placeholder first treats the folder as read-only:
#   /mnt/cachyos  the whole CachyOS btrfs (every subvolume, @home etc. as folders). The
#                 only CachyOS mount: Waterfox and sync-vesktop read the home through it
#                 as /mnt/cachyos/@home (desktop.cachyos.home, desktop/cachyos.nix).
#   /mnt/hdd      the 8 TB data HDD
#   /mnt/10tb     NFS share on the Proxmox host (address from the private site repo)
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
  optional = [
    "nofail"
    "x-systemd.device-timeout=5s"
    "x-systemd.mount-timeout=5s"
  ];
  lazy =
    optional
    ++ [
      "noauto"
      "x-systemd.automount"
      "x-systemd.idle-timeout=600"
    ];
in {
  configurations.nixos.desktop.module = {
    config,
    lib,
    ...
  }: {
    fileSystems."/mnt/cachyos" = lib.mkIf config.desktop.cachyos.present {
      device = "/dev/disk/by-uuid/25268a13-2c25-438e-affa-de1520eabc65";
      fsType = "btrfs";
      options = ["subvolid=5" "noatime" "compress=zstd:1"] ++ lazy;
    };

    fileSystems."/mnt/hdd" = {
      device = "/dev/disk/by-uuid/5af890b7-618e-4f99-a780-1d3fffdff3a1";
      fsType = "ext4";
      options = ["noatime"] ++ optional;
    };

    fileSystems."/mnt/10tb" = {
      device = "${site.ip.pve}:/mnt/10tb";
      fsType = "nfs";
      options =
        [
          "_netdev"
          "noatime"
          "nconnect=4" # four TCP connections for parallel transfers
          "timeo=900"
          "retrans=5"
        ]
        ++ optional;
    };
  };
}
