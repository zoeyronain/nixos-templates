{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # Nitter
    nitl = "journalctl -u nitter -f";
    nitr = "sudo systemctl restart nitter";
    nith = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1:8080/jack";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#nitter";
  };
}
