{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # TREK
    trl = "journalctl -u trek -f";
    trr = "sudo systemctl restart trek";
    trh = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1:3000/api/health";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#trek";
  };
}
