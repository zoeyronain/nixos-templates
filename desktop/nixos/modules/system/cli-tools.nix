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
      mosh
      mommy
      # Claude Code: plugin hooks run `node`, and `rtk` condenses command output.
      nodejs
      rtk
    ];
  };

  flake.modules.homeManager.base = {
    programs.git.enable = true;

    # mommy's config, copied from the old desktop's ~/.config/mommy/config.sh.
    xdg.configFile."mommy/config.sh".text = ''
      MOMMY_SWEETIE="Puppy"
    '';

    # GitHub CLI. Home Manager also makes it git's credential helper for github.com:
    # ~/.config/git/config is read-only, so `gh auth setup-git` can't add that itself.
    # Log in once with `gh auth login`.
    programs.gh = {
      enable = true;
      settings.git_protocol = "https";
    };

    # Shared by bash and zsh. nom wraps nix with a live build tree (nb/nd/ns).
    # nrs = rebuild and switch now; nrb = rebuild for the next boot (kernel, boot
    # entries), both through nom; nrp = pull the repo (fast-forward only). Run from
    # anywhere; the checkout is ~/nixos-templates.
    programs.bash.enable = true;
    home.shellAliases = {
      nb = "nom build";
      nd = "nom develop";
      ns = "nom shell";
      nrs = "sudo nixos-rebuild switch --flake ~/nixos-templates/desktop/nixos#desktop --log-format internal-json -v |& nom --json";
      nrb = "sudo nixos-rebuild boot --flake ~/nixos-templates/desktop/nixos#desktop --log-format internal-json -v |& nom --json";
      nrp = "git -C ~/nixos-templates pull --ff-only";
    };
  };
}
