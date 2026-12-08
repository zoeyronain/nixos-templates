# UHWMON (https://github.com/jurkovic-nikola/uhwmon): a kernel module that lets
# userspace programs publish sensors (temperatures, fans, ...) through the normal
# hwmon subsystem, so lm-sensors and system monitors see them. It talks to no
# hardware by itself; /dev/uhwmon is writable by the `uhwmon` group.
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.uhwmon = {
    config,
    pkgs,
    ...
  }: let
    kernel = config.boot.kernelPackages.kernel;
    uhwmon = pkgs.stdenv.mkDerivation {
      pname = "uhwmon";
      version = "0.1.0-unstable-2026-12-06";

      src = pkgs.fetchFromGitHub {
        owner = "jurkovic-nikola";
        repo = "uhwmon";
        rev = "3cdb4f4d4a175eeb70dc2e00444cb1189df3ab94";
        hash = "sha256-9WXeSalK4O0IZHm8rKPlUWVJmYV6ps8IPze/SOMrr+8=";
      };

      nativeBuildInputs = kernel.moduleBuildDependencies;
      hardeningDisable = ["pic"];
      makeFlags =
        config.boot.kernelPackages.kernelModuleMakeFlags
        ++ ["KDIR=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"];

      # The kernel's own modules_install: besides copying the .ko it writes the digest
      # file (.ko.cer) the module aggregation step expects.
      installPhase = ''
        runHook preInstall
        make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$PWD \
          $makeFlags INSTALL_MOD_PATH=$out modules_install
        runHook postInstall
      '';

      meta = {
        description = "Kernel module exposing userspace hardware sensors through hwmon";
        homepage = "https://github.com/jurkovic-nikola/uhwmon";
        license = pkgs.lib.licenses.gpl2Only;
        platforms = ["x86_64-linux"];
      };
    };
  in {
    boot.extraModulePackages = [uhwmon];
    boot.kernelModules = ["uhwmon"];

    users.groups.uhwmon = {};
    users.users.${username}.extraGroups = ["uhwmon"];
    services.udev.extraRules = ''
      SUBSYSTEM=="misc", KERNEL=="uhwmon", MODE="0660", GROUP="uhwmon"
    '';

    environment.systemPackages = [pkgs.lm_sensors];
  };
}
