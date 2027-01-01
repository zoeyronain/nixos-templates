# Base settings of every server template: locale, Nix, the admin user, SSH, a few tools,
# and the modules every host has. A host's own hosts/<name>/default.nix adds its name,
# services, extra packages and system.stateVersion.
{
  pkgs,
  username,
  ...
}: {
  imports = [
    ./firewall.nix
    ./vector-agent.nix
    ./node-exporter.nix
  ];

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
    jq
  ];
}
