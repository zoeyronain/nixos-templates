# NFS server for the Proxmox host, and only for it (export and firewall). Two shares:
# /mnt/hdd/proxmox and the user's home (mounted on Proxmox at /mnt/desktop). The CachyOS
# drive is no longer exported: it is being replaced by this NixOS install.
#
# /mnt/hdd/proxmox: NFSv4 only needs port 2049. no_root_squash because Proxmox writes its
# storage as root and unprivileged containers need their own owners kept. async for
# speed (about twice the write rate, far faster small files): a crash or power cut here
# can lose writes Proxmox was told were saved.
#
# /home/zastra: every request acts as the user (uid/gid 1000, all_squash), so even root
# on Proxmox only gets what the user can read and write. That includes the user's private
# files (~/.ssh, keyrings); the export is for the Proxmox host alone.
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
    services.nfs.server = {
      enable = true;
      createMountPoints = true;
      exports = ''
        ${share} ${site.ip.pve}(rw,async,no_subtree_check,no_root_squash)
        /home/${username} ${site.ip.pve}(rw,sync,no_subtree_check,all_squash,anonuid=1000,anongid=1000)
      '';
    };

    # rpc.mountd exits if etab doesn't exist yet (first start), and mounts then hang.
    systemd.services.nfs-mountd.preStart = "touch /var/lib/nfs/etab";

    # Never create or serve the folder while the data disk isn't mounted.
    systemd.services.nfs-mountd.unitConfig.RequiresMountsFor = share;
    systemd.services.nfs-server.unitConfig.RequiresMountsFor = share;

    networking.firewall.extraCommands = "iptables -A ${rule}";
  };
}
