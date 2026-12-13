# GPU passthrough to a Windows VM (AMD CPU, dual GPU, dynamic hand-over).
# The host desktop runs on the NVIDIA card, or on the Radeon 610M iGPU in a second
# login session that leaves the card free (import the `amdgpu` aspect too).
#
# The NVIDIA card stays on the host (CUDA works) until the VM starts. libvirt's
# `managed='yes'` hostdev then unbinds it from the nvidia driver, binds it to
# vfio-pci, and gives it back when the VM stops. Nothing may be using the card
# at that moment: run the desktop on the other GPU (see README, "Windows VM").
#
# The hook below stops nvidia-persistenced and Sunshine (they keep the card open)
# while the VM runs, closes OpenRGB (reopened afterwards) and leftover D-Bus
# monitors, and refuses to start the VM if anything else still has the card
# open: unbinding a busy card hangs the driver and libvirtd until a reboot.
# Define the VM itself in virt-manager (README has the steps).
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.vfio = {
    config,
    lib,
    pkgs,
    ...
  }: {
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
      # Hyprland's backend (aquamarine) honors AQ_DRM_DEVICES only at startup: when the
      # VM hands the NVIDIA card back, the iGPU session would open it again and the next
      # VM start would be refused. The patch applies the list to hotplugged GPUs too.
      nixpkgs.overlays = [
        (_: prev: {
          aquamarine = prev.aquamarine.overrideAttrs (old: {
            patches = (old.patches or []) ++ [./_aquamarine-hotplug.patch];
          });
        })
      ];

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
          vhostUserPackages = [pkgs.virtiofsd]; # share host folders with the VM
          # UEFI firmware (OVMF, incl. Secure Boot) ships with libvirt's QEMU.
        };
        hooks.qemu."10-gpu-passthrough" = let
          # "0000:01:00.0" -> domain, bus, slot, as the domain XML spells them.
          pci = lib.splitString ":" config.vfio.dgpuPciAddress;
          domain = lib.elemAt pci 0;
          bus = lib.elemAt pci 1;
          slot = lib.head (lib.splitString "." (lib.elemAt pci 2));
          gpuHostdev = "/domain/devices/hostdev[@type='pci']/source/address[@domain='0x${domain}' and @bus='0x${bus}' and @slot='0x${slot}']";
          systemctl = "${pkgs.systemd}/bin/systemctl";
        in
          pkgs.writeShellScript "gpu-passthrough-hook" ''
            PATH=${lib.makeBinPath [pkgs.coreutils pkgs.findutils pkgs.libxml2]}
            vm="$1"; op="$2"
            [ "$vm" = "${config.vfio.vmName}" ] || exit 0
            closed_openrgb=/run/gpu-passthrough-openrgb

            restore() {
              ${systemctl} start nvidia-persistenced.service 2>/dev/null || true
              ${systemctl} start sunshine-vm-start.service 2>/dev/null || true
              if [ -e "$closed_openrgb" ]; then
                rm -f "$closed_openrgb"
                ${systemctl} start --no-block openrgb-reopen.service || true
              fi
            }

            # "pid name" for every process with the card open.
            gpu_users() {
              match=(-lname '/dev/nvidia[0-9]*')
              for n in /sys/bus/pci/devices/${config.vfio.dgpuPciAddress}/drm/{card,renderD}*; do
                [ -e "$n" ] && match+=(-o -lname "/dev/dri/''${n##*/}")
              done
              find /proc/[0-9]*/fd \( "''${match[@]}" \) 2>/dev/null |
                cut -d/ -f3 | sort -un |
                while read -r pid; do echo "$pid $(cat "/proc/$pid/comm" 2>/dev/null)"; done
            }

            # Close the programs that hold the card without needing it, so they don't
            # block the VM: OpenRGB (it loads NVIDIA's library to look for lights on
            # the card) and the phone-connect plugin's D-Bus monitors, which outlive
            # the NVIDIA session.
            close_idle_gpu_users() {
              closed=()
              while read -r pid comm; do
                case "$comm $(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)" in
                  ".openrgb-wrappe "*)
                    kill "$pid" 2>/dev/null && closed+=("$pid") && touch "$closed_openrgb"
                    ;;
                  "gdbus gdbus monitor "*org.kde.kdeconnect*)
                    kill "$pid" 2>/dev/null && closed+=("$pid")
                    ;;
                esac
              done <<< "$(gpu_users)"
              # Give them up to 5 seconds to exit.
              for pid in "''${closed[@]}"; do
                for _ in {1..50}; do
                  [ -e "/proc/$pid" ] || break
                  sleep 0.1
                done
              done
            }

            case "$op" in
              prepare)
                # The domain XML is on stdin. Without the card in it (e.g. while
                # installing Windows on a virtual display) there is nothing to hand over.
                [ "$(xmllint --xpath "count(${gpuHostdev})" - 2>/dev/null)" != 0 ] || exit 0
                ${systemctl} start sunshine-vm-stop.service || true
                ${systemctl} stop nvidia-persistenced.service 2>/dev/null || true
                close_idle_gpu_users
                busy="$(gpu_users)"
                if [ -n "$busy" ]; then
                  restore
                  echo "Not starting ${config.vfio.vmName}: the NVIDIA card is in use by:" >&2
                  echo "$busy" >&2
                  echo 'Close these (log in to "Hyprland (iGPU, VM)"), then start the VM again.' >&2
                  exit 1
                fi
                ;;
              started)
                # Can't call virsh from inside the hook (the domain is locked), so
                # start the attach units without waiting.
                for d in /sys/bus/usb/devices/*; do
                  [ -r "$d/idVendor" ] || continue
                  id="$(cat "$d/idVendor"):$(cat "$d/idProduct")"
                  case " ${lib.concatStringsSep " " config.vfio.usbDevices} " in
                    *" $id "*) ${systemctl} start --no-block "vfio-usb-attach@$(basename "$d").service" ;;
                  esac
                done
                ;;
              release)
                restore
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
      # (aquamarine) must be told, since it would otherwise grab every GPU. The iGPU is
      # matched by driver (it is the only AMD GPU): its PCI bus number moves between boots.
      services.udev.extraRules = ''
        ${lib.concatMapStrings (id: let
            parts = lib.splitString ":" id;
          in ''
            SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="${lib.elemAt parts 0}", ATTR{idProduct}=="${lib.elemAt parts 1}", TAG+="systemd", ENV{SYSTEMD_WANTS}+="vfio-usb-attach@%k.service"
          '')
          config.vfio.usbDevices}
        SUBSYSTEM=="drm", KERNEL=="card[0-9]*", DRIVERS=="amdgpu", SYMLINK+="dri/igpu"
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
            # EGL and Vulkan load the NVIDIA driver too unless limited to Mesa, which
            # opens the card and keeps it busy.
            export __EGL_VENDOR_LIBRARY_FILENAMES=/run/opengl-driver/share/glvnd/egl_vendor.d/50_mesa.json:/run/opengl-driver-32/share/glvnd/egl_vendor.d/50_mesa.json
            export VK_DRIVER_FILES=/run/opengl-driver/share/vulkan/icd.d/radeon_icd.x86_64.json:/run/opengl-driver-32/share/vulkan/icd.d/radeon_icd.i686.json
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

      # Started by the hook when the VM stops, if it had closed OpenRGB. Runs it in
      # the user's session, which has the display variables.
      systemd.services.openrgb-reopen = {
        description = "Reopen OpenRGB after the Windows VM";
        serviceConfig = {
          Type = "oneshot";
          User = username;
        };
        script = ''
          export XDG_RUNTIME_DIR="/run/user/$(${pkgs.coreutils}/bin/id -u)"
          ${pkgs.systemd}/bin/systemd-run --user --collect /run/current-system/sw/bin/openrgb --startminimized
        '';
      };

      # The hook runs as root outside the user's session, where `systemctl --user -M`
      # fails ("Transport endpoint is not connected"). These two run as the user and
      # reach the session through XDG_RUNTIME_DIR, like openrgb-reopen above.
      systemd.services.sunshine-vm-stop = {
        description = "Stop Sunshine before the Windows VM takes the NVIDIA card";
        serviceConfig = {
          Type = "oneshot";
          User = username;
        };
        script = ''
          export XDG_RUNTIME_DIR="/run/user/$(${pkgs.coreutils}/bin/id -u)"
          ctl="${pkgs.systemd}/bin/systemctl --user"
          if $ctl is-active --quiet sunshine.service; then
            ${pkgs.coreutils}/bin/touch "$XDG_RUNTIME_DIR/gpu-passthrough-sunshine"
            $ctl stop sunshine.service
          fi
        '';
      };
      systemd.services.sunshine-vm-start = {
        description = "Start Sunshine again after the Windows VM, if the hook stopped it";
        serviceConfig = {
          Type = "oneshot";
          User = username;
        };
        script = ''
          export XDG_RUNTIME_DIR="/run/user/$(${pkgs.coreutils}/bin/id -u)"
          marker="$XDG_RUNTIME_DIR/gpu-passthrough-sunshine"
          if [ -e "$marker" ]; then
            ${pkgs.coreutils}/bin/rm -f "$marker"
            ${pkgs.systemd}/bin/systemctl --user start sunshine.service
          fi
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
          # The iGPU session limits EGL and Vulkan to Mesa; lift that for this program.
          unset __EGL_VENDOR_LIBRARY_FILENAMES VK_DRIVER_FILES
          exec "$@"
        '')
      ];
    };
  };
}
