# Luciole, Noctalia's native Wayland file manager, next to Nemo (Nemo stays the default
# for folders). GVfs for Trash and remote folders comes from modules/desktop/file-manager.nix.
{inputs, ...}: {
  flake.modules.nixos.desktop = {
    imports = [inputs.luciole.nixosModules.default];
    programs.luciole.enable = true;
  };
}
