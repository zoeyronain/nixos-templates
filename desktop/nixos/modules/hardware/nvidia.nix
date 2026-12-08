# NVIDIA open kernel modules (Turing / RTX 20xx and newer), Wayland-ready.
{
  flake.modules.nixos.nvidia = {
    config,
    pkgs,
    ...
  }: {
    services.xserver.videoDrivers = ["nvidia"];

    hardware.graphics = {
      enable = true;
      extraPackages = [pkgs.nvidia-vaapi-driver];
    };

    hardware.nvidia = {
      open = true;
      modesetting.enable = true;
      # Saves VRAM on suspend; avoids a black screen on resume.
      powerManagement.enable = true;
      nvidiaSettings = true;
      # Built against the CachyOS kernel. If it fails on a brand-new kernel, try `.beta`.
      package = config.boot.kernelPackages.nvidiaPackages.stable;
    };

    environment.sessionVariables = {
      LIBVA_DRIVER_NAME = "nvidia";
      __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      NVD_BACKEND = "direct";
    };

    environment.systemPackages = [pkgs.nvtop];
  };
}
