{
  pkgs,
  username,
  site,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ../../modules/cloudflare-real-ip.nix
    ../../modules/nginx.nix
    ../../../../common/modules/firewall.nix
    ../../../../common/modules/vector-agent.nix
    ../../../../common/modules/node-exporter.nix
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
  time.timeZone = "America/Chicago";
  i18n.defaultLocale = "en_US.UTF-8";

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = ["@wheel"];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # --- Admin user -----------------------------------------------------------
  programs.zsh.enable = true;
  users.users.${username} = {
    isNormalUser = true;
    extraGroups = ["wheel"];
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHRArVi3Uo2aU2G67SIF3FB63HhK6+7gkQj1l2UGApWG"
    ];
  };
  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  environment.systemPackages = with pkgs; [
    vim
    kitty.terminfo # the desktop terminal; without it ncurses tools (htop under sudo) fail over SSH
    git
    curl
    rsync
    sqlite
    openssl
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
