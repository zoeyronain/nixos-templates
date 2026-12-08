# Pairs aspects across classes: for every `flake.modules.homeManager.<aspect>`,
# the NixOS aspect of the same name gets it as a Home Manager shared module.
# So a host that imports `nixos.desktop` automatically gets `homeManager.desktop`
# too, and a feature file can define both halves without any wiring.
{
  config,
  lib,
  ...
}: {
  flake.modules.nixos =
    lib.mapAttrs (_aspect: hmModule: {
      home-manager.sharedModules = [hmModule];
    })
    config.flake.modules.homeManager;
}
