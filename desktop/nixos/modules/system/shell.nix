# zsh with oh-my-zsh as the login shell. Aliases are in cli-tools.nix.
{
  config,
  inputs,
  ...
}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.base = {pkgs, ...}: {
    imports = [inputs.nix-index-database.nixosModules.nix-index];
    # `nix-locate`, the zsh command-not-found handler and `comma` (`, cmd`), with a prebuilt database.
    programs.nix-index-database.comma.enable = true;

    programs.zsh.enable = true;
    users.users.${username}.shell = pkgs.zsh;
  };

  flake.modules.homeManager.base = {pkgs, ...}: {
    # The oh-my-zsh plugins above do the shell init for starship, zoxide and eza,
    # so the Home Manager zsh integrations are off to avoid initialising twice.
    # zsh-syntax-highlighting is the programs.zsh option below, not an omz plugin.
    # Prompt: the pastel-powerline preset (`starship preset pastel-powerline`).
    programs.starship = {
      enable = true;
      enableZshIntegration = false;
      settings = builtins.fromTOML (builtins.readFile ./starship-pastel-powerline.toml);
    };
    programs.zoxide = {
      enable = true;
      enableZshIntegration = false;
    };
    programs.eza = {
      enable = true;
      enableZshIntegration = false;
      icons = "auto";
      git = true;
    };
    programs.tmux.enable = true;
    # `tldr` client (tealdeer); the omz tldr plugin needs the binary.
    programs.tealdeer = {
      enable = true;
      settings.updates.auto_update = true;
    };
    # thefuck was removed from nixpkgs (broken on Python 3.12+); pay-respects is its successor.
    programs.pay-respects = {
      enable = true;
      options = ["--alias" "fuck"];
    };
    home.packages = [pkgs.chroma]; # colorize plugin backend

    programs.zsh = {
      enable = true;
      autosuggestion.enable = true;
      syntaxHighlighting.enable = true;
      oh-my-zsh = {
        enable = true;
        theme = ""; # the prompt is starship
        plugins = [
          "git"
          "history"
          "direnv"
          "ssh"
          "starship"
          "sudo"
          "systemd"
          "systemadmin"
          "tldr"
          "tmux"
          "vscode"
          "zoxide"
          "eza"
          "gh"
          "history-substring-search"
          "branch"
          "colorize"
          "command-not-found"
        ];
      };
      # One history for all folders and open terminals, without repeats.
      history = {
        size = 100000;
        save = 100000;
        extended = true; # with the time of each command (`history -i`)
        ignoreAllDups = true;
      };
      initContent = ''
        # Type a part of a command, then up/down: only commands containing it. The plugin
        # binds one of the two codes that terminals send for the arrow keys.
        bindkey '^[[A' history-substring-search-up
        bindkey '^[[B' history-substring-search-down
        bindkey '^[OA' history-substring-search-up
        bindkey '^[OB' history-substring-search-down

        # Fetch banner on interactive shells. Not in the terminal VS Code's OpenCode extension
        # opens: it types `opencode` right away, and hyfetch throws away what was typed.
        [[ -z $OPENCODE_CALLER ]] && command -v hyfetch >/dev/null && hyfetch
      '';
    };
  };
}
