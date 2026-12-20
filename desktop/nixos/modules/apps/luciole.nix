# Luciole, Noctalia's native Wayland file manager: the default for folders and Super+E
# (site configs); Nemo stays installed. GVfs for Trash and remote folders and the
# inode/directory default come from modules/desktop/file-manager.nix.
{inputs, ...}: {
  flake.modules.nixos.desktop = {
    imports = [inputs.luciole.nixosModules.default];
    programs.luciole.enable = true;
  };
}
