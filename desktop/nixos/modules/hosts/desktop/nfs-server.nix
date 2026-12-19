# NFS server for the Proxmox host, and only for it (export and firewall). Shares:
# /mnt/hdd/proxmox, the user's home, and the whole CachyOS drive when there is one
# (further down).
#
# /mnt/hdd/proxmox: NFSv4 only needs port 2049. no_root_squash because Proxmox writes its
# storage as root and unprivileged containers need their own owners kept. async for
# speed (about twice the write rate, far faster small files): a crash or power cut here
# can lose writes Proxmox was told were saved.
{
  inputs,
  config,
  ...
}: let
  inherit (config.my) username;
  site = import "${inputs.site}/site.nix";
  share = "/mnt/hdd/proxmox";
  rule = "nixos-fw -p tcp -s ${site.ip.pve} --dport 2049 -j nixos-fw-accept";
in {
  configurations.nixos.desktop.module = {
    config,
    lib,
    ...
  }: {
    services.nfs.server = {
      enable = true;
      createMountPoints = true;
      # The CachyOS drive: every request acts as the CachyOS user (uid 1000), so its
      # system files can't be changed from there; sync because an OS lives on it.
      # fsid and crossmnt are for btrfs and its subvolumes; mountpoint keeps the empty
      # folder from being shared if the drive isn't mounted.
      #
      # /home/zastra: every request acts as the user (uid/gid 1000, all_squash), so even
      # root on Proxmox only gets what the user can read and write. That includes the
      # user's private files (~/.ssh, keyrings); the export is for the Proxmox host alone.
      exports =
        ''
          ${share} ${site.ip.pve}(rw,async,no_subtree_check,no_root_squash)
          /home/${username} ${site.ip.pve}(rw,sync,no_subtree_check,all_squash,anonuid=1000,anongid=1000)
        ''
        + lib.optionalString config.desktop.cachyos.present ''
          /mnt/cachyos ${site.ip.pve}(rw,sync,no_subtree_check,all_squash,anonuid=1000,anongid=1000,crossmnt,mountpoint,fsid=${baseNameOf config.fileSystems."/mnt/cachyos".device})
        '';
    };

    # rpc.mountd exits if etab doesn't exist yet (first start), and mounts then hang.
    systemd.services.nfs-mountd.preStart = "touch /var/lib/nfs/etab";

    # Never create or serve the folder while the data disk isn't mounted.
    systemd.services.nfs-mountd.unitConfig.RequiresMountsFor = share;
    systemd.services.nfs-server.unitConfig.RequiresMountsFor = share;
    # Wait for the CachyOS drive, without taking the other share down if it fails.
    systemd.services.nfs-server.wants = lib.optional config.desktop.cachyos.present "mnt-cachyos.mount";
    systemd.services.nfs-server.after = lib.optional config.desktop.cachyos.present "mnt-cachyos.mount";

    networking.firewall.extraCommands = "iptables -A ${rule}";
  };
}
