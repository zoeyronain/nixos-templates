{pkgs, ...}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    dig
  ];

  programs.zsh.shellAliases = {
    # Dependency-Track
    dl = "journalctl -u podman-dtrack-apiserver -f";
    dr = "sudo systemctl restart podman-dtrack-apiserver podman-dtrack-frontend";
    dh = "curl -s http://127.0.0.1:9000/health/ready";
  };
}
