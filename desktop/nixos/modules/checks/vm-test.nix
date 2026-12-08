# Boots the real "desktop" config in QEMU and checks it came up.
# Disko filesystems/swap and the bootloader are replaced by the test VM's own,
# so this tests the OS, not the disk layout (checks.disko-desktop covers that).
{
  config,
  inputs,
  ...
}: let
  inherit (config.my) username;
  host = config.configurations.nixos.desktop.module;
in {
  perSystem = {pkgs, ...}: {
    checks.vm-test = inputs.nixpkgs.lib.nixos.runTest {
      name = "desktop-vm-test";
      hostPkgs = pkgs;
      # node.pkgs unset: the node evaluates nixpkgs itself, so the host's
      # allowUnfree + CachyOS overlay apply exactly as on real hardware.

      nodes.machine = {
        imports = [host];
        virtualisation = {
          memorySize = 8192;
          cores = 4;
          diskSize = 16384;
        };
      };

      testScript = ''
        machine.start()

        with subtest("boots to multi-user with the CachyOS kernel"):
            machine.wait_for_unit("multi-user.target")
            kernel = machine.succeed("uname -r").strip()
            print(f"kernel: {kernel}")
            assert "cachyos" in kernel, f"expected a CachyOS kernel, got {kernel}"

        with subtest("core services are up"):
            for unit in ["NetworkManager.service", "greetd.service",
                         "bluetooth.service", "upower.service",
                         "power-profiles-daemon.service"]:
                machine.wait_for_unit(unit)

        with subtest("NVIDIA open driver and CUDA are installed"):
            machine.succeed("modinfo nvidia | grep -i 'license:.*Dual MIT/GPL'")
            machine.succeed("command -v nvidia-smi")
            machine.succeed("command -v nvcc")

        with subtest("Hyprland session is installed"):
            machine.succeed("command -v Hyprland")
            machine.succeed("ls /run/current-system/sw/share/wayland-sessions/ | grep -i hyprland")

        with subtest("Home Manager activated for ${username}"):
            machine.wait_for_unit("home-manager-${username}.service")
            machine.succeed("test -L /home/${username}/.config/hypr/hyprland.lua")
            machine.succeed("grep -q 'noctalia' /home/${username}/.config/hypr/hyprland.lua")

        with subtest("apps are on ${username}'s PATH"):
            # "|" separates alternatives where the nixpkgs binary name varies.
            for exe in ["noctalia", "omp", "claude", "code", "antigravity",
                        "vesktop", "Telegram|telegram-desktop", "krita",
                        "lutris", "prismlauncher", "protonup-rs", "unityhub",
                        "termius-app|termius", "kitty", "firefox", "steam",
                        "sops", "age", "devenv", "direnv"]:
                cmd = " || ".join(f"command -v {e}" for e in exe.split("|"))
                machine.succeed(f"su - ${username} -c '{cmd}'")
      '';
    };
  };
}
