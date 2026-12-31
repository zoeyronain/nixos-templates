# ryzen_smu kernel driver + zensmu (CLI, `zensmu top` TUI, `zensmu-gui`).
# zensmu wants brauliobo's maintained fork of the driver (Zen 5 support, mailbox
# fixes), not the older amkillam snapshot nixpkgs ships, so the nixpkgs package's
# source is swapped for the pinned flake input.
# Damage from running the CPU outside AMD's specs isn't covered by warranty.
{inputs, ...}: {
  flake.modules.nixos.ryzen-smu = {
    config,
    pkgs,
    ...
  }: let
    ryzenSmu = config.boot.kernelPackages.ryzen-smu.overrideAttrs (_: {
      version = "0.4.2";
      src = inputs.ryzen-smu-src;
    });

    zensmu = pkgs.rustPlatform.buildRustPackage {
      pname = "zensmu";
      version = "0.13.19";
      src = inputs.zensmu-src;
      cargoLock.lockFile = "${inputs.zensmu-src}/Cargo.lock";

      # These exercise DKMS packaging and /tmp ownership, which the build sandbox
      # can't provide. NixOS builds the driver itself, so DKMS is unused. The last one
      # pins a thread to CPU 0, which the builder container's CPU set does not allow
      # (sched_setaffinity: Invalid argument).
      checkFlags = [
        "--skip=driver::tests::driver_staging_directory_is_private"
        "--skip=driver::tests::temporary_parent_requires_trusted_ancestors_and_fallback"
        "--skip=driver::tests::thin_packaging_hooks_are_consistent_valid_shell_and_delegate_to_zensmu"
        "--skip=bench::sweep::tests::per_core_sweep_with_transient_workload_records_recommended_curve"
      ];

      nativeBuildInputs = with pkgs; [pkg-config makeWrapper];
      buildInputs = with pkgs; [wayland libxkbcommon libGL libx11 libxcursor libxi libxrandr];

      # The GUI loads GL/Wayland/X11 at runtime.
      postFixup = ''
        wrapProgram $out/bin/zensmu-gui \
          --prefix LD_LIBRARY_PATH : ${pkgs.lib.makeLibraryPath (with pkgs; [wayland libxkbcommon libGL libx11 libxcursor libxi libxrandr])}
      '';

      meta.mainProgram = "zensmu";
    };
  in {
    boot.extraModulePackages = [ryzenSmu];
    boot.kernelModules = ["ryzen_smu"];
    environment.systemPackages = [ryzenSmu zensmu];
  };
}
