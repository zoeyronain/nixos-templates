# `nix fmt` formats the whole tree.
{
  perSystem = {pkgs, ...}: {
    formatter = pkgs.nixfmt-tree;
  };
}
