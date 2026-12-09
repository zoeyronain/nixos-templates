# Secure Boot for the bare-metal desktop.
#
# With a CachyOS install (desktop.cachyos.present): CachyOS already runs Secure Boot in
# user mode with sbctl keys, so the firmware trusts them. lanzaboote signs NixOS's boot
# files with the SAME keys, so you can leave Secure Boot on and boot either system. The
# keys are NOT in this repo: copy /var/lib/sbctl from CachyOS once (README, "Secure Boot").
# Without CachyOS (`standalone`): lanzaboote creates its own keys in /var/lib/sbctl on
# first use; they still have to be enrolled in the firmware once (README).
#
# Only the desktop host imports this (not the qemu-igpu test VM).
{inputs, ...}: {
  flake.modules.nixos.secureboot = {
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [inputs.lanzaboote.nixosModules.lanzaboote];

    # lanzaboote replaces systemd-boot (base enables it).
    boot.loader.systemd-boot.enable = lib.mkForce false;
    boot.lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
      # Creates the keys if missing; only when CachyOS's keys are not there to reuse.
      autoGenerateKeys.enable = !config.desktop.cachyos.present;
    };

    environment.systemPackages = [pkgs.sbctl];
  };
}
