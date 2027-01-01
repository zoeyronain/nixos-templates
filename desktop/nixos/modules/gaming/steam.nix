{
  config,
  inputs,
  ...
}: {
  flake.modules.nixos.gaming = {pkgs, ...}: let
    # x86-64-v3 build of Proton-CachyOS.
    proton-cachyos = inputs.proton-cachyos.packages.${pkgs.stdenv.hostPlatform.system}.proton-cachyos-v3;
  in {
    programs.steam = {
      enable = true;
      remotePlay.openFirewall = true;
      localNetworkGameTransfers.openFirewall = true;
      gamescopeSession.enable = true;
      extraCompatPackages = [
        pkgs.proton-ge-bin
        proton-cachyos
      ];
      # The Steam bootstrap script shells out to xterm for its setup/repair messages;
      # without it a first-run failure shows only "missing xterm".
      extraPackages = [pkgs.xterm];
    };

    # Fixed path for launchers that only take a folder (Lucid); the store path changes
    # with every update.
    environment.etc."proton-cachyos".source = proton-cachyos.steamcompattool;
    # ... and both Protons in the folder where launchers (Lucid, ViceLauncher) look for
    # system-wide ones, so they show up in their lists. Steam gets them from
    # extraCompatPackages and does not see this folder (it has its own /usr).
    systemd.tmpfiles.rules = [
      "d /usr/share/steam/compatibilitytools.d 0755 root root -"
      "L+ /usr/share/steam/compatibilitytools.d/proton-cachyos - - - - ${proton-cachyos.steamcompattool}"
      "L+ /usr/share/steam/compatibilitytools.d/proton-ge - - - - ${pkgs.proton-ge-bin.steamcompattool}"
    ];

    programs.gamemode.enable = true;
    programs.gamescope = {
      enable = true;
      capSysNice = true;
    };
    users.users.${config.my.username}.extraGroups = ["gamemode"];

    environment.systemPackages = [pkgs.mangohud];
    # Same Vulkan layer files in /etc: launchers such as ViceLauncher look for MangoHud only
    # in /usr/share, /etc and ~/.local/share, never in /run/current-system.
    environment.etc."vulkan/implicit_layer.d/MangoHud.x86_64.json".source = "${pkgs.mangohud}/share/vulkan/implicit_layer.d/MangoHud.x86_64.json";
    environment.etc."vulkan/implicit_layer.d/MangoHud.x86.json".source = "${pkgs.mangohud}/share/vulkan/implicit_layer.d/MangoHud.x86.json";

    # 32-bit GL for Proton / older games
    hardware.graphics.enable32Bit = true;
  };
}
