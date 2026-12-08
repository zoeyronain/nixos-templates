# nixos-generate-config output is a plain NixOS module, so it lives in a
# `_`-prefixed file that import-tree skips, and is imported here.
{
  configurations.nixos.qemu-igpu.module = {
    imports = [./_hardware-configuration.nix];
  };
}
