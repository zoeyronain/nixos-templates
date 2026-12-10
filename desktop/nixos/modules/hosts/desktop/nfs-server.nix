# NFS server: /mnt/hdd/proxmox for the Proxmox host, and only for it (export and
# firewall). NFSv4 only needs port 2049. no_root_squash because Proxmox writes its
# storage as root and unprivileged containers need their own owners kept. async for
# speed (about twice the write rate, far faster small files): a crash or power cut here
# can lose writes Proxmox was told were saved.
{inputs, ...}: let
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
