# zsh with oh-my-zsh as the login shell. Aliases are in cli-tools.nix.
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.base = {pkgs, ...}: {
    programs.zsh.enable = true;
    users.users.${username}.shell = pkgs.zsh;
  };

  flake.modules.homeManager.base = {
    programs.zsh = {
      enable = true;
      autosuggestion.enable = true;
      syntaxHighlighting.enable = true;
      oh-my-zsh = {
        enable = true;
        theme = "robbyrussell";
        plugins = ["git" "sudo" "history" "direnv"];
      };
      # Fetch banner on interactive shells.
      initContent = "command -v hyfetch >/dev/null && hyfetch";
    };
  };
}
