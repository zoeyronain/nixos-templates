# AMD GPU (amdgpu kernel driver + Mesa RADV/radeonsi), Wayland-ready.
{
  flake.modules.nixos.amdgpu = {pkgs, ...}: {
    # Load early so the console and greeter come up on the AMD GPU.
    boot.initrd.kernelModules = ["amdgpu"];
    services.xserver.videoDrivers = ["amdgpu"];
    hardware.enableRedistributableFirmware = true;

    hardware.graphics.enable = true;

    environment.sessionVariables.LIBVA_DRIVER_NAME = "radeonsi";

    environment.systemPackages = with pkgs; [
      nvtopPackages.amd
      libva-utils
      vulkan-tools
    ];
  };
}
