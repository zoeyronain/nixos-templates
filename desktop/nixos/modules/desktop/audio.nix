{
  flake.modules.nixos.desktop = {pkgs, ...}: {
    security.rtkit.enable = true;
    services.pulseaudio.enable = false;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      # jack.enable is deprecated (global LD_LIBRARY_PATH). Run JACK apps via `pw-jack <app>`.
    };
    # pactl/pacmd for scripts and Noctalia; they talk to PipeWire's Pulse server.
    environment.systemPackages = [
      pkgs.pavucontrol
      pkgs.pulseaudio
    ];
  };
}
