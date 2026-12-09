# Configure the desktop as if the CachyOS install no longer exists:
#  - no /mnt/cachyos mount (the one CachyOS mount, which Waterfox and sync-vesktop read through);
#  - ~/.waterfox is a normal local directory (not a link into the CachyOS home);
#  - no `sync-vesktop` (it copies from the CachyOS home);
#  - NixOS owns the Secure Boot keys: lanzaboote creates them if missing (enrolling
#    them in the firmware is still a manual step, README "Secure Boot").
# Nothing here deletes data. Copy what you want from the CachyOS home (Waterfox profile,
# Vesktop, ...) BEFORE the CachyOS disk goes, while the mounts still exist.
{
  flake.modules.nixos.standalone = {
    desktop.cachyos.present = false;
  };
}
