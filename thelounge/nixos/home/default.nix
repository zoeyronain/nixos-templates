{...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  programs.zsh.shellAliases = {
    # The Lounge
    tll = "journalctl -u thelounge -f";
    tlr = "sudo systemctl restart thelounge";
    tlu = "sudo -u thelounge thelounge list"; # users; add: sudo -u thelounge thelounge add <name>
    rebuild = "sudo nixos-rebuild switch --flake /etc/nixos#thelounge";
  };
}
