{config, ...}: {
  flake.modules.nixos.gaming = {pkgs, ...}: {
    programs.steam = {
      enable = true;
      remotePlay.openFirewall = true;
      localNetworkGameTransfers.openFirewall = true;
      gamescopeSession.enable = true;
      extraCompatPackages = [pkgs.proton-ge-bin];
      # The Steam bootstrap script shells out to xterm for its setup/repair messages;
      # without it a first-run failure shows only "missing xterm".
      extraPackages = [pkgs.xterm];
    };

    programs.gamemode.enable = true;
    programs.gamescope = {
      enable = true;
      capSysNice = true;
    };
    users.users.${config.my.username}.extraGroups = ["gamemode"];

    environment.systemPackages = [pkgs.mangohud];

    # 32-bit GL for Proton / older games
    hardware.graphics.enable32Bit = true;
  };
}
