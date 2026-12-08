# Host "qemu-igpu": the desktop config on the AMD Radeon 610M iGPU instead of
# NVIDIA, for the local QEMU/KVM VM that gets the iGPU (71:00.0/.1) through
# vfio-pci. Other files in this folder add the disk layout and hardware.
{config, ...}: {
  configurations.nixos.qemu-igpu.module = {
    imports = with config.flake.modules.nixos; [
      base
      desktop
      amdgpu
      gaming
      dev
    ];

    nixpkgs.hostPlatform = "x86_64-linux";
    networking.hostName = "qemu-igpu";

    # QEMU's emulated `-vga std` card grabs fbcon first (via bochs-drm, or via
    # simpledrm on its firmware framebuffer when bochs is gone), so the console
    # and tuigreet (tty1) would draw only in the QEMU window and the iGPU's
    # outputs stay dark. Without both, amdgpu is the only display.
    # The serial console (ttyS0) still works.
    boot.blacklistedKernelModules = ["bochs"];
    boot.kernelParams = [
      "initcall_blacklist=simpledrm_platform_driver_init"
      "console=tty0"
      "console=ttyS0,115200n8"
    ];

    services.qemuGuest.enable = true;

    # Release of the first install. Don't bump on upgrades.
    system.stateVersion = "26.05";
  };
}
