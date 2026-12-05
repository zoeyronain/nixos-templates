{ pkgs, username, ... }:
{
  imports = [
    ./hardware-configuration.nix
    ../../modules/vaultwarden.nix
    ../../modules/firewall.nix
    ../../modules/ddclient-cloudflare.nix
  ];

  # Served through the edge proxy (CT 802), which owns vault.<id-domain> in
  # Cloudflare, so this host keeps no A records of its own.
  ddns.cloudflare.records = { };

  networking.hostName = "vaultwarden";
  time.timeZone = "America/Chicago";
  i18n.defaultLocale = "en_US.UTF-8";

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [ "@wheel" ];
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
    extraGroups = [ "wheel" ];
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
    git
    curl
    rsync
    sqlite
    jq
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  # (>= 24.11 also makes the data dir /var/lib/vaultwarden.)
  system.stateVersion = "26.11";
}
