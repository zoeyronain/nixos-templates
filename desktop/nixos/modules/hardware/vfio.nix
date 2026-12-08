# GPU passthrough to a Windows VM (AMD CPU, dual GPU, dynamic hand-over).
# The host desktop runs on the NVIDIA card, or on the Radeon 610M iGPU in a second
# login session that leaves the card free (import the `amdgpu` aspect too).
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

    options.vfio.dgpuPciAddress = lib.mkOption {
      type = lib.types.str;
      default = "0000:01:00.0";
      description = ''
        PCI address of the NVIDIA card. The default Hyprland session renders on it; while
        it does, the VM can't take the card: log out and pick the "Hyprland (iGPU, VM)"
        session before starting the VM.
      '';
    };

    options.vfio.usbDevices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = ''
        Single USB devices (`vendor:product`) handed to the VM while it runs, including ones
        plugged in or re-enumerated later (the Index resets itself often). Matched per
        device, so two with the same ID are both passed. Empty by default: the VM gets whole
        USB controllers instead (README), which covers the Index, keyboard and mouse cable.
      '';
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
            started)
              # Can't call virsh from inside the hook (the domain is locked), so
              # start the attach units without waiting.
              for d in /sys/bus/usb/devices/*; do
                [ -r "$d/idVendor" ] || continue
                id="$(cat "$d/idVendor"):$(cat "$d/idProduct")"
                case " ${lib.concatStringsSep " " config.vfio.usbDevices} " in
                  *" $id "*) ${pkgs.systemd}/bin/systemctl start --no-block "vfio-usb-attach@$(basename "$d").service" ;;
                esac
              done
              ;;
            release)
              ${pkgs.systemd}/bin/systemctl start nvidia-persistenced.service 2>/dev/null || true
              ;;
          esac
          exit 0
        '';
      };

      # Two Hyprland sessions, picked at the login screen. The default one renders on
      # the NVIDIA card only (LG + Samsung on its ports). "Hyprland (iGPU, VM)" renders
      # on the iGPU only (Samsung on HDMI), which leaves the NVIDIA card idle and free
      # to hand to the VM: log out, pick it, then start the VM. One GPU per session
      # also avoids the Samsung (cabled to both GPUs) showing up twice.
      # /dev/dri/{igpu,dgpu} are stable names (card numbers change); Hyprland's backend
      # (aquamarine) must be told, since it would otherwise grab every GPU.
      services.udev.extraRules = ''
        ${lib.concatMapStrings (id: let
            parts = lib.splitString ":" id;
          in ''
            SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="${lib.elemAt parts 0}", ATTR{idProduct}=="${lib.elemAt parts 1}", TAG+="systemd", ENV{SYSTEMD_WANTS}+="vfio-usb-attach@%k.service"
          '')
          config.vfio.usbDevices}
        SUBSYSTEM=="drm", KERNEL=="card[0-9]*", KERNELS=="${config.vfio.igpuPciAddress}", SYMLINK+="dri/igpu"
        SUBSYSTEM=="drm", KERNEL=="card[0-9]*", KERNELS=="${config.vfio.dgpuPciAddress}", SYMLINK+="dri/dgpu"
      '';
      environment.sessionVariables = {
        AQ_DRM_DEVICES = "/dev/dri/dgpu";
        # The amdgpu aspect also sets this; the default session renders on NVIDIA.
        LIBVA_DRIVER_NAME = lib.mkForce "nvidia";
      };

      services.displayManager.sessionPackages = let
        session = {
          id,
          name,
          comment,
          env,
        }:
          (pkgs.writeTextDir "share/wayland-sessions/${id}.desktop" ''
            [Desktop Entry]
            Name=${name}
            Comment=${comment}
            Exec=${pkgs.writeShellScript id ''
              ${env}
              exec ${lib.getExe' config.programs.hyprland.package "start-hyprland"}
            ''}
            Type=Application
            DesktopNames=Hyprland
          '')
          .overrideAttrs (old: {
            passthru = (old.passthru or {}) // {providedSessions = [id];};
          });
      in [
        (session {
          id = "hyprland-igpu";
          name = "Hyprland (iGPU, VM)";
          comment = "Hyprland on the iGPU only; the NVIDIA card stays free for the Windows VM";
          env = ''
            export AQ_DRM_DEVICES=/dev/dri/igpu
            # GL/VA-API default to the iGPU (Mesa) instead of the nvidia aspect's values.
            export LIBVA_DRIVER_NAME=radeonsi
            export __GLX_VENDOR_LIBRARY_NAME=mesa
          '';
        })
        # For running this config where the udev names above don't exist, e.g. inside a
        # test VM that gets only the iGPU (at another PCI address): Hyprland picks the
        # GPUs itself.
        (session {
          id = "hyprland-any-gpu";
          name = "Hyprland (any GPU)";
          comment = "Hyprland on whatever GPUs it finds (no /dev/dri/igpu or dgpu needed)";
          env = ''
            unset AQ_DRM_DEVICES
            export LIBVA_DRIVER_NAME=radeonsi
            export __GLX_VENDOR_LIBRARY_NAME=mesa
          '';
        })
      ];

      # Attaches one USB device (instance = kernel name, e.g. 8-2) to the running VM.
      # Triggered by udev when the device appears and by the hook at VM start. Does
      # nothing while the VM is off; libvirt returns the device when the VM stops.
      systemd.services."vfio-usb-attach@" = {
        description = "Pass USB device %i to the Windows VM";
        serviceConfig.Type = "oneshot";
        path = [
          pkgs.libvirt
          pkgs.coreutils
        ];
        scriptArgs = "%i";
        script = ''
          dom="${config.vfio.vmName}"
          dev="/sys/bus/usb/devices/$1"
          [ -r "$dev/busnum" ] || exit 0
          # Never pass a hub: the host would lose every device behind it, and those
          # are the ones we want. Pass its children (each is attached on its own).
          [ "$(cat "$dev/bDeviceClass")" = 09 ] && exit 0
          [ "$(virsh -c qemu:///system domstate "$dom" 2>/dev/null)" = running ] || exit 0
          bus=$(cat "$dev/busnum"); num=$(cat "$dev/devnum")
          virsh -c qemu:///system attach-device "$dom" /dev/stdin --live <<EOF
          <hostdev mode='subsystem' type='usb' managed='yes'>
            <source><address bus='$bus' device='$num'/></source>
          </hostdev>
          EOF
        '';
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
