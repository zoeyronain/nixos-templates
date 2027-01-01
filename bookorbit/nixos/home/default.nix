{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # BookOrbit
    bol = "journalctl -u bookorbit -f";
    bor = "sudo systemctl restart bookorbit";
    boh = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1:3000/";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#bookorbit";
  };
}
