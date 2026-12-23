{
  pkgs,
  username,
  site,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ../../modules/apps.nix
    ../../modules/firewall.nix
    ../../modules/vector-agent.nix
    ../../modules/node-exporter.nix
    ../../modules/authentik-agent.nix
    ../../modules/fluxer.nix
    ../../modules/bots.nix
    ../../modules/backup.nix
  ];

  networking.hostName = "fluxer";
  time.timeZone = "America/Chicago";
  i18n.defaultLocale = "en_US.UTF-8";

  # Permanent address (VM 117 keeps .171 for chat.<chat-domain>).
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-lan" = {
    matchConfig.Name = "en*";
    address = ["${site.ip.fluxer}/${toString site.lan.prefixLength}"];
    gateway = [site.lan.gateway];
    dns = [site.lan.dns "1.1.1.1"]; # the second one answers while the house DNS server is down
  };

  # Off until cutover: no container starts on boot, so no bot token or Fluxer
  # instance is live on two machines at once. Set to true at cutover.
  apps.live = true;

  # sops-nix decrypts with this VM's SSH host key (its age form is a recipient
  # in ../../.sops.yaml). Secrets land in /run/secrets/<name>; the app secrets
  # are declared by modules/apps.nix in their own formats, so gitops.nix only
  # handles the access token for the private `site` input and the authentik Agent
  # enrollment token (modules/authentik-agent.nix reads /var/lib/secrets/...).
  gitops.binarySecrets = ["nix-access-tokens" "authentik-agent-enroll.env"];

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

  services.qemuGuest.enable = true;

  environment.systemPackages = with pkgs; [
    vim
    kitty.terminfo # the desktop terminal; without it ncurses tools (htop under sudo) fail over SSH
    git
    curl
    rsync
    jq
    zstd
    age
    sops
    rclone
    htop
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
