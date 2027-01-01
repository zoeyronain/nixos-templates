{
  pkgs,
  username,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ../../modules/prometheus.nix
    ../../../../common/modules/firewall.nix
    ../../modules/grafana.nix
    ../../modules/orb.nix
    ../../modules/logs.nix
    ../../../../common/modules/vector-agent.nix
    ../../../../common/modules/node-exporter.nix
    ../../../../common/modules/authentik-agent.nix
    ../../modules/dashboards.nix
  ];

  networking.hostName = "monitoring";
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
    jq
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
