{
  flake.modules.nixos.desktop = {modulesPath, ...}: {
    imports = [
      (modulesPath + "/profiles/qemu-guest.nix")
    ];

    # Enable QEMU Guest Agent for clean shutdowns, IP reporting, and backup fs-freeze
    services.qemuGuest.enable = true;
    services.spice-vdagentd.enable = true;
    # Optional: Enable serial console access for `qm terminal <vmid>` and xterm.js
    boot.kernelParams = [
      "console=tty0"
      "console=ttyS0,115200n8"
    ];

    # Optional: Automatic root partition growth when resizing the disk in Proxmox
    boot.growPartition = true;
  };
}
