# Extra disks under /mnt, mounted at boot, all nofail so boot never waits on them. The
# local ones are not automounts: a file manager that sees the placeholder first treats the
# folder as read-only, and an NFS export needs the real filesystem. /mnt/10tb is the
# exception, an automount that attaches on first access:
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
in {
  configurations.nixos.desktop.module = {
    config,
    lib,
    ...
  }: {
    fileSystems."/mnt/cachyos" = lib.mkIf config.desktop.cachyos.present {
      device = "/dev/disk/by-uuid/25268a13-2c25-438e-affa-de1520eabc65";
      fsType = "btrfs";
      options = ["subvolid=5" "noatime" "compress=zstd:1"] ++ optional;
    };

    fileSystems."/mnt/hdd" = {
      device = "/dev/disk/by-uuid/5af890b7-618e-4f99-a780-1d3fffdff3a1";
      fsType = "ext4";
      options = ["noatime"] ++ optional;
    };

    # Some VM disks live on /mnt/hdd. Without this libvirt can start first (after an unclean
    # shutdown the journal recovery took over a minute) and its storage pool and VMs stay off.
    # `wants` + `after`, not `requires`: if the disk is missing, libvirt still starts.
    systemd.services.libvirtd = {
      wants = ["mnt-hdd.mount"];
      after = ["mnt-hdd.mount"];
    };

    fileSystems."/mnt/10tb" = {
      device = "${site.ip.pve}:/mnt/10tb";
      fsType = "nfs";
      # An automount: nothing attaches until something opens the folder (as on CachyOS), and
      # it detaches after 10 idle minutes. A boot-time mount raced the network and the NFS
      # client services on the first boot and timed out.
      options = [
        "_netdev"
        "noatime"
        "nconnect=4" # four TCP connections for parallel transfers
        "timeo=900"
        "retrans=5"
        "nofail"
        "noauto"
        "x-systemd.automount"
        "x-systemd.idle-timeout=10min"
        "x-systemd.mount-timeout=30s"
      ];
    };
  };
}
