{
  pkgs,
  site,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/cloudflare-real-ip.nix
    ../../modules/nginx.nix
    ../../../../common/modules/authentik-agent.nix
    ../../modules/bluesky-pds.nix
    ../../modules/ddclient-cloudflare.nix
  ];

  # Cloudflare A records that follow this host's public IP (private site repo).
  ddns.cloudflare.records = site.ddns.edge;

  # sops secrets that live outside /var/lib/secrets (scripts/pull-secrets.sh
  # collects them): the Proxmox UI certificate nginx serves, readable by nginx.
  # The Cloudflare credentials for certbot stay at /var/lib/secrets/cloudflare.ini
  # (modules/nginx.nix passes that path to `certbot renew`).
  gitops.secretOptions = {
    "pveproxy-ssl.key" = {
      path = "/etc/nginx/pveproxy-ssl.key";
      group = "nginx";
      mode = "0440";
    };
    "pveproxy-ssl.pem" = {
      path = "/etc/nginx/pveproxy-ssl.pem";
      group = "nginx";
      mode = "0444";
    };
  };

  networking.hostName = "edge";

  environment.systemPackages = with pkgs; [
    sqlite
    openssl
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
