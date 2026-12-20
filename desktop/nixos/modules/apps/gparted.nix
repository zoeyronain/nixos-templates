# GParted for partitioning disks, with the tools it needs to create NTFS, exFAT and
# FAT32 partitions (it greys out file systems whose mkfs tool is missing):
#   ntfs3g      mkntfs, ntfsresize, ntfsfix (also the ntfs-3g mount helper)
#   exfatprogs  mkfs.exfat
#   dosfstools  mkfs.fat
# GParted asks for root through polkit (Noctalia's agent, polkit_agent in the site
# Noctalia config); its root window opens through Xwayland, which the
# `xhost +SI:localuser:root` line in the session autostart allows.
{
  flake.modules.nixos.desktop = {pkgs, ...}: {
    boot.supportedFilesystems.ntfs = true;
    environment.systemPackages = with pkgs; [
      gparted
      ntfs3g
      exfatprogs
      dosfstools
    ];
  };
}
