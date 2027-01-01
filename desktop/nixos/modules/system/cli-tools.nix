{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
in {
  flake.modules.nixos.base = {pkgs, ...}: {
    environment.systemPackages = with pkgs; [
      git
      vim
      wget
      curl
      unzip
      usbutils # lsusb
      htop
      psmisc # killall, pstree, fuser
      shellcheck # lint the repo's scripts (scripts/*.sh)
      hyfetch
      nix-output-monitor
      mosh
      mommy
      # Claude Code: plugin hooks run `node`, and `rtk` condenses command output.
      nodejs
      rtk
    ];
  };

  flake.modules.homeManager.base = {lib, ...}: let
    # `kitten ssh` copies kitty's terminfo to the remote host, so typing doesn't render
    # garbled there. It only works inside kitty, so other terminals keep plain ssh.
    kittenSsh = ''
      if [[ $TERM == xterm-kitty ]]; then alias ssh='kitten ssh'; fi
    '';
  in {
    programs.zsh.initContent =
      kittenSsh
      + ''

        # mommy at the right of the prompt, by the last command's exit status. TERM=dumb keeps its
        # raw color codes out: zsh counts them as text and then types over the prompt. %F colors it.
        set -o PROMPT_SUBST
        RPS1='%F{5}$(TERM=dumb mommy -1 -s $?)%f' # the single quotes are required
      '';
    programs.bash.initExtra = kittenSsh;

    programs.git = {
      enable = true;
      # Author from the private site repo, to keep it out of this public one.
      settings.user = {inherit (site.git) name email;};
    };

    # mommy's config, copied from the old desktop's ~/.config/mommy/config.sh.
    xdg.configFile."mommy/config.sh".text = ''
      MOMMY_SWEETIE="Puppy"
    '';

    # GitHub CLI. Home Manager makes it git's credential helper for github.com:
    # ~/.config/git/config is read-only, so `gh auth setup-git` can't add that itself.
    # gh also has to WRITE ~/.config/gh/config.yml (`gh auth login` sets git_protocol
    # there), and a Home Manager file is a read-only store link, so that one file is
    # not managed: it is created below as a normal file, once, and gh owns it after.
    # Log in once with `gh auth login`.
    programs.gh.enable = true;
    xdg.configFile."gh/config.yml".enable = lib.mkForce false;
    home.activation.ghConfig = lib.hm.dag.entryAfter ["linkGeneration"] ''
      f="$HOME/.config/gh/config.yml"
      mkdir -p "$HOME/.config/gh"
      if [ -L "$f" ]; then
        cp --remove-destination "$(readlink -f "$f")" "$f" && chmod u+w "$f"
      elif [ ! -e "$f" ]; then
        printf 'version: "1"\ngit_protocol: https\n' > "$f"
      fi
    '';

    # Shared by bash and zsh. nom wraps nix with a live build tree (nb/nd/ns).
    # nrs = rebuild and switch now; nrb = rebuild for the next boot (kernel, boot
    # entries), both through nom, building the flake host `desktop` (the machine's
    # hostname is PupTop, so not `$(hostname)`); nrp = pull the repo (fast-forward
    # only). Run from anywhere; the checkout is ~/projects/nixOS-templates.
    programs.bash.enable = true;
    home.shellAliases = {
      nb = "nom build";
      nd = "nom develop";
      ns = "nom shell";
      nrs = "sudo nixos-rebuild switch --flake ~/projects/nixOS-templates/desktop/nixos#desktop --log-format internal-json -v |& nom --json";
      nrb = "sudo nixos-rebuild boot --flake ~/projects/nixOS-templates/desktop/nixos#desktop --log-format internal-json -v |& nom --json";
      nrp = "git -C ~/projects/nixOS-templates pull --ff-only";
    };
  };
}
