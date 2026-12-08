# devenv for your projects: `devenv init` in any repo, auto-loaded by direnv.
{
  flake.modules.nixos.dev = {
    nix.settings = {
      extra-substituters = ["https://devenv.cachix.org"];
      extra-trusted-public-keys = [
        "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
      ];
    };
  };

  flake.modules.homeManager.dev = {pkgs, ...}: {
    home.packages = [pkgs.devenv];

    programs.direnv = {
      enable = true;
      nix-direnv.enable = true;
    };
    # direnv hooks need a shell managed by Home Manager.
    programs.bash.enable = true;
  };
}
