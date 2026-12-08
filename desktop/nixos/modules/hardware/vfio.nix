# GPU passthrough to a Windows VM (AMD CPU, dual GPU, dynamic hand-over).
# The host desktop runs on the Radeon 610M iGPU (import the `amdgpu` aspect too).
#
# The NVIDIA card stays on the host (CUDA works) until the VM starts. libvirt's
# `managed='yes'` hostdev then unbinds it from the nvidia driver, binds it to
# vfio-pci, and gives it back when the VM stops. Nothing may be using the card
# at that moment: run the desktop on the other GPU (see README, "Windows VM").
#
# The hook below stops nvidia-persistenced (it keeps the card open) while the
# VM runs. Define the VM itself in virt-manager (README has the steps).
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.vfio = {
    config,
    lib,
    pkgs,
    ...
  }: {
    options.vfio.igpuPciAddress = lib.mkOption {
      type = lib.types.str;
      default = "0000:71:00.0";
      description = "PCI address of the GPU the host desktop runs on (the Radeon 610M iGPU).";
    };

    options.vfio.vmName = lib.mkOption {
      type = lib.types.str;
      default = "win11";
      description = "libvirt domain name that gets the GPU; the hook only acts on this VM.";
    };

    config = {
      # IOMMU on, passthrough mode for host devices (less overhead).
      boot.kernelParams = [
        "amd_iommu=on"
        "iommu=pt"
      ];
      # Loaded, but not bound to anything: vfio-pci claims the card at VM start.
      boot.kernelModules = [
        "vfio"
        "vfio_iommu_type1"
        "vfio_pci"
      ];

      virtualisation.libvirtd = {
        enable = true;
        onBoot = "ignore";
        onShutdown = "shutdown";
        qemu = {
          package = pkgs.qemu_kvm;
          runAsRoot = true;
          swtpm.enable = true; # TPM 2.0 for Windows 11
          # UEFI firmware (OVMF, incl. Secure Boot) ships with libvirt's QEMU.
        };
        hooks.qemu."10-gpu-passthrough" = pkgs.writeShellScript "gpu-passthrough-hook" ''
          vm="$1"; op="$2"
          [ "$vm" = "${config.vfio.vmName}" ] || exit 0
          case "$op" in
            prepare)
              ${pkgs.systemd}/bin/systemctl stop nvidia-persistenced.service 2>/dev/null || true
              ;;
            release)
              ${pkgs.systemd}/bin/systemctl start nvidia-persistenced.service 2>/dev/null || true
              ;;
          esac
          exit 0
        '';
      };

      # The desktop renders on the iGPU, so the NVIDIA card is idle and free to hand
      # to the VM. /dev/dri/igpu is a stable name (card numbers change); Hyprland's
      # backend (aquamarine) must be told, since it would otherwise grab every GPU.
      services.udev.extraRules = ''
        SUBSYSTEM=="drm", KERNEL=="card[0-9]*", KERNELS=="${config.vfio.igpuPciAddress}", SYMLINK+="dri/igpu"
      '';
      environment.sessionVariables = {
        AQ_DRM_DEVICES = "/dev/dri/igpu";
        # Undo what the nvidia aspect sets: GL/VA-API default to the iGPU (Mesa).
        LIBVA_DRIVER_NAME = lib.mkForce "radeonsi";
        __GLX_VENDOR_LIBRARY_NAME = lib.mkForce "mesa";
      };

      programs.virt-manager.enable = true;
      users.users.${username}.extraGroups = [
        "libvirtd"
        "kvm"
      ];

      environment.systemPackages = [
        pkgs.pciutils
        # Run one program on the NVIDIA card (CUDA needs no wrapper): `nvidia-offload steam`.
        # Close it before starting the VM, or the card stays busy.
        (pkgs.writeShellScriptBin "nvidia-offload" ''
          export __NV_PRIME_RENDER_OFFLOAD=1 __VK_LAYER_NV_optimus=NVIDIA_only
          export __GLX_VENDOR_LIBRARY_NAME=nvidia
          exec "$@"
        '')
      ];
    };
  };
}
