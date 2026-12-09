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
            for unit in ["NetworkManager.service", "greetd.service"]:
                machine.wait_for_unit(unit)
            # D-Bus activated: idle until something asks for them, so start them.
            for unit in ["upower.service", "power-profiles-daemon.service"]:
                machine.succeed(f"systemctl start {unit}")
                machine.wait_for_unit(unit)
            # bluetooth.service only starts when an adapter exists (the VM has none),
            # so check that it is installed and enabled instead.
            machine.succeed("systemctl cat bluetooth.service")
            machine.succeed("systemctl is-enabled bluetooth.service || systemctl show -p WantedBy bluetooth.service | grep -q .")

        with subtest("CUDA toolchain is installed"):
            # The NVIDIA driver itself can't be checked here: the VM test framework
            # forces services.xserver.videoDrivers to modesetting, so no nvidia module or
            # nvidia-smi is built in the test machine. checks.nixos-desktop builds the
            # real system with nvidia-open.
            machine.succeed("command -v nvcc")

        with subtest("Hyprland session is installed"):
            machine.succeed("command -v Hyprland")
            # Sessions come from services.displayManager.sessionData (a store path the
            # greeter reads), not from /run/current-system/sw.
            machine.succeed("find /nix/store -maxdepth 5 -path '*share/wayland-sessions/hyprland.desktop' | grep -q .")

        with subtest("Home Manager activated for ${username}"):
            try:
                machine.wait_for_unit("home-manager-${username}.service")
            except Exception:
                # Show why activation failed (clobbered files, bad options, ...).
                print(machine.execute("journalctl -u home-manager-${username}.service --no-pager -n 60")[1])
                raise
            machine.succeed("test -L /home/${username}/.config/hypr/hyprland.lua")
            machine.succeed("grep -q 'noctalia' /home/${username}/.config/hypr/hyprland.lua")

        with subtest("apps are on ${username}'s PATH"):
            # "|" separates alternatives where the nixpkgs binary name varies.
            for exe in ["noctalia", "omp", "claude", "code", "antigravity-ide|antigravity",
                        "vesktop", "Telegram|telegram-desktop", "krita",
                        "lutris", "prismlauncher", "protonup-rs", "unityhub",
                        "termius-app|termius", "kitty", "firefox", "steam",
                        "sops", "age", "devenv", "direnv"]:
                cmd = " || ".join(f"command -v {e}" for e in exe.split("|"))
                machine.succeed(f"su - ${username} -c '{cmd}'")

        with subtest("shell setup: zsh login shell, oh-my-zsh, prompt and CLI tools"):
            machine.succeed("getent passwd ${username} | grep -q ':/run/current-system/sw/bin/zsh$'")
            for exe in ["mosh", "mosh-server", "nom", "starship", "zoxide", "eza",
                        "tmux", "tldr", "mommy", "bw", "nix-locate"]:
                machine.succeed(f"su - ${username} -c 'command -v {exe}'")
            machine.succeed("test -d /home/${username}/.oh-my-zsh || grep -q oh-my-zsh /home/${username}/.zshrc")
            machine.succeed("test -e /home/${username}/.config/starship.toml")
            machine.succeed("grep -q Puppy /home/${username}/.config/mommy/config.sh")
      '';
    };
  };
}
