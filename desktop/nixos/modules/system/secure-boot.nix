# Secure Boot for the bare-metal desktop, sharing the keys with CachyOS.
#
# CachyOS already runs Secure Boot in user mode with sbctl keys, so the firmware
# trusts them. lanzaboote signs NixOS's boot files with the SAME keys, so you
# can leave Secure Boot on and boot either system. The keys are NOT in this repo:
# copy /var/lib/sbctl from CachyOS once (README, "Secure Boot").
#
# Only the desktop host imports this (not the qemu-igpu test VM).
{inputs, ...}: {
  flake.modules.nixos.secureboot = {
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
    };

    environment.systemPackages = [pkgs.sbctl];
  };
}
