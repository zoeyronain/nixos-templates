{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # BookStack
    bsl = "journalctl -u phpfpm-bookstack -u bookstack-setup -u nginx -f";
    bsr = "sudo systemctl restart phpfpm-bookstack";
    bsh = "curl -s -o /dev/null -w '%{http_code}\\n' http://127.0.0.1/login";
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#bookstack";
  };
}
