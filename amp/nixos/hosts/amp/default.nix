{
  pkgs,
  username,
  site,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ../../modules/amp.nix
    ../../modules/firewall.nix
    ../../modules/vector-agent.nix
    ../../modules/node-exporter.nix
    ../../modules/authentik-agent.nix
  ];

  networking.hostName = "amp";
  time.timeZone = "America/Chicago";
  i18n.defaultLocale = "en_US.UTF-8";

  # Static address on the VM's virtio NIC: .96, taken over from the retired Debian
  # VM 145 at cutover (2026-12-05); it was .97 while both ran.
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-lan" = {
    matchConfig.Name = "en*";
    address = ["${site.ip.amp}/${toString site.lan.prefixLength}"];
    gateway = [site.lan.gateway];
    dns = [site.lan.dns "1.1.1.1"]; # the second one answers while the house DNS server is down
  };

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
    jq
    unzip
    htop
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
