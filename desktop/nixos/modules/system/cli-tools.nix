{
  flake.modules.nixos.base = {pkgs, ...}: {
    environment.systemPackages = with pkgs; [
      git
      vim
      wget
      curl
      unzip
      hyfetch
      nix-output-monitor
    ];
  };

  flake.modules.homeManager.base = {
    programs.git.enable = true;

    # nom wraps nix with a live build tree; nh-style aliases for the common verbs.
    programs.bash = {
      enable = true;
      shellAliases = {
        nb = "nom build";
        nd = "nom develop";
        ns = "nom shell";
        nrs = "sudo nixos-rebuild switch --flake . --log-format internal-json -v |& nom --json";
      };
    };
  };
}
