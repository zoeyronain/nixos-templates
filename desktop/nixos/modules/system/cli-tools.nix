{
  flake.modules.nixos.base = {pkgs, ...}: {
    environment.systemPackages = with pkgs; [
      git
      vim
      wget
      curl
      unzip
      hyfetch
    ];
  };

  flake.modules.homeManager.base = {
    programs.git.enable = true;

    # nrs = rebuild and switch now; nrb = rebuild for the next boot (kernel, boot
    # entries); nrp = pull the repo (fast-forward only). Run from anywhere; the checkout is ~/nixos-templates.
    programs.bash.enable = true;
    home.shellAliases = {
      nrs = "sudo nixos-rebuild switch --flake ~/nixos-templates/desktop/nixos#desktop";
      nrb = "sudo nixos-rebuild boot --flake ~/nixos-templates/desktop/nixos#desktop";
      nrp = "git -C ~/nixos-templates pull --ff-only";
    };
  };
}
