{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # Forgejo
    fjl = "journalctl -u forgejo -f";
    fjr = "sudo systemctl restart forgejo";
    fjh = "curl -s http://127.0.0.1:3000/api/healthz";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#forgejo";
  };
}
