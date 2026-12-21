# nixos-generate-config output is a plain NixOS module, so it lives in a
# `_`-prefixed file that import-tree skips, and is imported here.
{
  configurations.nixos.desktop.module = {
    imports = [./_hardware-configuration.nix];

    # Motherboard sensors: the ASRock X870 Steel Legend's Super I/O is a Nuvoton
    # NCT6686D (sensors-detect: "unknown chip with ID 0xd441"). The nct6683 driver
    # supports it without `force`: voltages, fans, PWM and board temperatures in
    # `sensors` (nct6686-isa-0a20).
    boot.kernelModules = ["nct6683"];
  };
}
