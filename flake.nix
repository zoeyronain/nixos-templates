{
  description = "nixos-templates repo tooling: Nix checks with git-hooks.nix (no hosts here)";

  # Dev tooling only. Every host is its own flake in <name>/nixos with its own lock;
  # nothing here is built or deployed.
  #   nix run .#hooks               run the checks on staged files (.githooks/pre-commit)
  #   nix run .#hooks -- --all-files    run them on every tracked file
  #   nix flake check               run them sandboxed (CI: .github/workflows/lint.yml)
  #   nix fmt                       format with alejandra
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    git-hooks,
    ...
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};

    pre-commit = git-hooks.lib.${system}.run {
      src = ./.;
      # .githooks stays the hooks dir (leak guard); git-hooks.nix only runs checks.
      install.enable = false;
      hooks = {
        alejandra.enable = true; # format
        deadnix.enable = true; # unused bindings and arguments
        statix.enable = true; # lints; settings in statix.toml
      };
    };
  in {
    checks.${system}.pre-commit = pre-commit;

    packages.${system}.hooks = pkgs.writeShellApplication {
      name = "hooks";
      text = ''
        exec ${pkgs.lib.getExe pre-commit.config.package} run \
          --config ${pre-commit.config.configFile} "$@"
      '';
    };

    # alejandra reads stdin when given no paths; plain `nix fmt` should format the repo.
    formatter.${system} = pkgs.writeShellApplication {
      name = "fmt";
      text = ''
        if [ "$#" -eq 0 ]; then set -- .; fi
        exec ${pkgs.lib.getExe pkgs.alejandra} "$@"
      '';
    };
  };
}
