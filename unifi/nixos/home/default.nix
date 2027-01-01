{pkgs, ...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    dig
  ];

  programs.zsh.shellAliases = {
    # UniFi
    ul = "journalctl -u unifi -f";
    ur = "sudo systemctl restart unifi";
    uh = "curl -sk https://127.0.0.1:8443/status";
  };
}
