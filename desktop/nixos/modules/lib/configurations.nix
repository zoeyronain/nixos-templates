# Hosts are declared as `configurations.nixos.<name>.module`; any number of
# files can add to the same host (it's a deferredModule, so they merge).
# This turns each one into:
#   - flake.nixosConfigurations.<name>
#   - checks.<system>.nixos-<name>   (system closure builds)
#   - checks.<system>.disko-<name>   (disk layout builds, if the host uses disko)
{
  lib,
  config,
  inputs,
  ...
}: {
  options.configurations.nixos = lib.mkOption {
    type = lib.types.lazyAttrsOf (
      lib.types.submodule {
        options.module = lib.mkOption {
          type = lib.types.deferredModule;
          description = "NixOS module for this host.";
        };
      }
    );
    default = {};
  };

  config.flake = {
    nixosConfigurations =
      lib.mapAttrs (
        _name: host: inputs.nixpkgs.lib.nixosSystem {modules = [host.module];}
      )
      config.configurations.nixos;

    checks = lib.mkMerge (
      lib.mapAttrsToList (
        name: nixos: let
          build = nixos.config.system.build;
        in {
          ${nixos.config.nixpkgs.hostPlatform.system} =
            {
              "nixos-${name}" = build.toplevel;
            }
            // lib.optionalAttrs (build ? diskoScript) {"disko-${name}" = build.diskoScript;};
        }
      )
      config.flake.nixosConfigurations
    );
  };
}
