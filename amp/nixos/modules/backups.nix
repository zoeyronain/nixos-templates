# /mnt/10tb: the Proxmox host's 10 TB HDD over NFS, at the same path as on the old VM 145.
# The Backuper plugin in Vanilla01 saves to /mnt/10tb/minecraftBackups/Vanilla (its
# config.yml), so the mount point must not change.
#
# The export maps every client user to the folder's owner (all_squash), so the amp user can
# write without a matching uid. An automount: boot never waits for it, and while the share is
# away a backup fails instead of filling the VM's own disk.
{site, ...}: {
  fileSystems."/mnt/10tb" = {
    device = "${site.ip.pve}:/mnt/10tb";
    fsType = "nfs";
    options = [
      "_netdev"
      "noatime"
      "nofail"
      "noauto"
      "x-systemd.automount"
      "x-systemd.mount-timeout=30s"
    ];
  };
}
