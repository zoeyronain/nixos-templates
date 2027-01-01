# AMD GPU (amdgpu kernel driver + Mesa RADV/radeonsi), Wayland-ready.
{
  flake.modules.nixos.amdgpu = {pkgs, ...}: {
    # Load early so the console and greeter come up on the AMD GPU.
    boot.initrd.kernelModules = ["amdgpu"];
    services.xserver.videoDrivers = ["amdgpu"];
    hardware.enableRedistributableFirmware = true;

    hardware.graphics.enable = true;

    environment.sessionVariables = {
      LIBVA_DRIVER_NAME = "radeonsi";
      # Mesa 26.3.3's ARM Mali driver prints "failed to connect to vdrm backend" in
      # every Vulkan app. No such GPU here, so the loader skips it. Drop this once a
      # Mesa update is quiet again.
      VK_LOADER_DRIVERS_DISABLE = "*panfrost*";
    };

    environment.systemPackages = with pkgs; [
      nvtop
      libva-utils
      vulkan-tools
    ];
  };
}
