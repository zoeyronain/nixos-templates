{
  pkgs,
  site,
  ...
}: {
  imports = [../../../common/home/base.nix];

  home.stateVersion = "26.11";

  home.packages = with pkgs; [
    dig
  ];

  programs.zsh.shellAliases = {
    # Prometheus
    proml = "journalctl -u prometheus -f";
    promr = "sudo systemctl restart prometheus";
    promt = "curl -s http://127.0.0.1:9090/api/v1/targets | jq -r '.data.activeTargets[] | \"\\(.labels.job)\\t\\(.health)\\t\\(.lastError)\"'";
    # Proxmox VE exporter
    pvel = "journalctl -u prometheus-pve-exporter -f";
    pveh = "curl -s 'http://127.0.0.1:9221/pve?target=${site.ip.pve}' | head";
    # Grafana
    grafl = "journalctl -u grafana -f";
    grafr = "sudo systemctl restart grafana";
    grafh = "curl -s http://127.0.0.1:3000/api/health";
  };
}
