# Dev shell for working on this repo, built with devenv.
# Enter with:  nix develop --no-pure-eval   (devenv needs the working directory)
{inputs, ...}: {
  imports = [inputs.devenv.flakeModule];

  perSystem = {
    pkgs,
    lib,
    ...
  }: {
    devenv.shells.default = {
      name = "nixos-desktop";

      # devenv takes its root from $PWD, which is empty in pure evaluation
      # (`nix flake check`, `nix flake show`), tripping its "could not determine the
      # current directory" assertion. Fall back to a placeholder so the flake evaluates;
      # `nix develop --no-pure-eval` still gets the real working directory.
      devenv.root = let
        pwd = builtins.getEnv "PWD";
      in
        if pwd != ""
        then pwd
        else "/tmp/nixos-desktop-devenv";

      # devenv exposes OCI container images as flake packages by default; building them
      # needs the nix2container and mk-shell-bin inputs. Not used here, so drop them.
      containers = lib.mkForce {};

      languages.nix.enable = true; # nixd / nil language server

      packages = with pkgs; [
        nixfmt-tree
        sops
        age
        ssh-to-age
        nvd # diff two system generations
      ];

      enterShell = ''
        echo "nixos-desktop dev shell"
        echo "  check:   nix build .#checks.x86_64-linux.nixos-desktop -L"
        echo "  vm test: nix build .#checks.x86_64-linux.vm-test -L"
        echo "  secrets: sops secrets/secrets.yaml"
      '';
    };
  };
}
