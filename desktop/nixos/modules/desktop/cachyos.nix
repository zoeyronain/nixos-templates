# Whether a CachyOS install still exists next to this one. It decides what depends on
# it: the /mnt/cachyos mount, the Waterfox profile link (desktop/waterfox.nix),
# `sync-vesktop` (apps/chat.nix) and where the Secure Boot keys come from
# (system/secure-boot.nix). Default true (the dual-boot setup); the `standalone`
# aspect (system/standalone.nix) sets it to false.
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.desktop = {lib, ...}: {
    options.desktop.cachyos.home = lib.mkOption {
      type = lib.types.str;
      default = "/mnt/cachyos/@home/${username}";
      readOnly = true;
      description = ''
        The CachyOS home as seen from here: the @home subvolume under the one
        /mnt/cachyos mount (hosts/desktop/mounts.nix). Waterfox's profile link and
        sync-vesktop both read it, so there is no second mount for the home.
      '';
    };

    options.desktop.cachyos.present = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "A CachyOS install still exists on this machine and this config reads from it.";
    };
  };
}
