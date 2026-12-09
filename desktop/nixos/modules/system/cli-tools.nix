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
  };
}
