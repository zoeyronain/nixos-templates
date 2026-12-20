# EXPERIMENTAL: gpu-unlock-ada (https://github.com/JustAResearcher/gpu-unlock-ada), a
# kernel module that runs before the NVIDIA driver and lifts the Ada tensor-throughput
# limit (FP16/BF16 with FP32 accumulate, about 2x) on the RTX 4080 SUPER (10de:2702,
# AD103, "ad103_experimental", exact PCI address). It runs a community payload on the
# GPU's security processor; the project documents the card as tested on one board.
# Read its README before booting this. NOT part of the default boot.
#
# It is only a boot entry: `specialisation.gpu-unlock` (shown as "gpu-unlock" in the
# boot menu). The default entry is unchanged, so a bad outcome means picking the normal
# entry. The unlock needs a fresh card, so the first attempt is a cold boot (power off,
# not reboot). Check afterwards:
#   journalctl -k -b | grep gpu_unlock      # wants "gpu_unlock: unlocked"
#
# The firmware is generated locally at build time from NVIDIA 610.43.03 inputs pinned by
# SHA-256 (nothing NVIDIA ships is stored in this repo). The module only does something
# when `gpu_unlock.targets=` is on the kernel command line, which only this entry sets.
_: {
  flake.modules.nixos.gpu-unlock = {
    config,
    lib,
    pkgs,
    ...
  }: let
    nv = "610.43.03";
    kernel = config.boot.kernelPackages.kernel;

    src = pkgs.fetchFromGitHub {
      owner = "JustAResearcher";
      repo = "gpu-unlock-ada";
      rev = "d28c485418c3d9d034cd4bac19200bc33dd3453b";
      hash = "sha256-+asA7z8uR3dwJROyK8xl2Xe2VvWmVv/vZ8nx/SjB4fk=";
    };

    nvidiaSource = pkgs.fetchurl {
      url = "https://download.nvidia.com/XFree86/NVIDIA-kernel-module-source/NVIDIA-kernel-module-source-${nv}.tar.xz";
      sha256 = "7e118923c7a23edc36114d63273a46e3e04e9af98695a42203e7ac2dfe9fc1dc";
    };
    # Only the GSP firmware inside this Arch package is used (generate_v67.py extracts it).
    # From the Arch Linux Archive, which keeps every version (the CachyOS archive drops
    # old ones, which broke the build with a 404 once the driver moved on).
    nvidiaUtilsSha256 = "c3367ff68632ac7daf6ca50ef7cbdd1cb5d09f7fe0b26125b312c73e52a34cf4";
    nvidiaUtils = pkgs.fetchurl {
      url = "https://archive.archlinux.org/packages/n/nvidia-utils/nvidia-utils-${nv}-1-x86_64.pkg.tar.zst";
      sha256 = nvidiaUtilsSha256;
    };

    firmwareFiles = [
      "booter_load_ga102.bin"
      "gsp_ga10x.bin"
      "gsp_boot_ga102.bin"
      "gsp_boot_desc_ga102.bin"
      "v67-ga102-${nv}.bin"
      "booter_load_ad102.bin"
      "gsp_boot_ad102.bin"
      "gsp_boot_desc_ad102.bin"
      "v67-ad102-${nv}-four-plm.bin"
    ];

    firmware = pkgs.stdenvNoCC.mkDerivation {
      pname = "gpu-unlock-firmware";
      version = nv;
      inherit src;
      nativeBuildInputs = [pkgs.python3 pkgs.zstd pkgs.xz];
      dontConfigure = true;
      buildPhase = ''
        runHook preBuild
        mkdir nvsrc assets
        # The script pins the SHA-256 of the whole CachyOS package. The Arch package has
        # another one, so swap only that pin; the pins on the extracted GSP firmware and on
        # both generated images stay, and fail the build if the firmware is not identical.
        substituteInPlace firmware/generate_v67.py \
          --replace-fail e17e7c92eeffa178b0fe1f40eb17a47095f8fc3ce4a77bf115cf5bd5a4df86e9 ${nvidiaUtilsSha256}
        tar -xf ${nvidiaSource} -C nvsrc
        python3 firmware/generate_v67.py ${nvidiaUtils} assets
        python3 firmware/extract_boot_assets.py nvsrc/NVIDIA-kernel-module-source-${nv} assets
        python3 firmware/extract_boot_assets.py nvsrc/NVIDIA-kernel-module-source-${nv} assets --chip ad102
        runHook postBuild
      '';
      installPhase = ''
        runHook preInstall
        for f in ${lib.concatStringsSep " " firmwareFiles}; do
          install -Dm644 assets/$f $out/lib/firmware/gpu-unlock/${nv}/$f
        done
        runHook postInstall
      '';
      meta = {
        description = "Locally generated, pinned NVIDIA ${nv} firmware assets for gpu-unlock";
        license = lib.licenses.unfree;
      };
    };

    gpuUnlock = pkgs.stdenv.mkDerivation {
      pname = "gpu-unlock";
      version = "1.1.1";
      inherit src;
      sourceRoot = "source/kernel/gpu_unlock";

      nativeBuildInputs = kernel.moduleBuildDependencies;
      hardeningDisable = ["pic"];
      makeFlags =
        config.boot.kernelPackages.kernelModuleMakeFlags
        ++ ["KDIR=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"];

      # The kernel's own modules_install (also writes the digest file the module
      # aggregation step expects).
      installPhase = ''
        runHook preInstall
        make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$PWD \
          $makeFlags INSTALL_MOD_PATH=$out modules_install
        runHook postInstall
      '';

      meta = {
        description = "Kernel module that lifts the Ada tensor-throughput limit before NVIDIA loads";
        homepage = "https://github.com/JustAResearcher/gpu-unlock-ada";
        license = lib.licenses.gpl2Only;
        platforms = ["x86_64-linux"];
      };
    };
  in {
    options.gpuUnlock.pciAddress = lib.mkOption {
      type = lib.types.str;
      default = "0000:01:00.0";
      description = ''
        Exact PCI address of the card to unlock (lspci -D). Never `all`: the AD103 cards
        are only accepted by exact address.
      '';
    };

    config.specialisation.gpu-unlock.configuration = {
      system.nixos.tags = ["gpu-unlock"];
      boot.extraModulePackages = [gpuUnlock];
      # In the initramfs, so it runs before the NVIDIA driver binds the card.
      boot.initrd.kernelModules = ["gpu_unlock"];
      hardware.firmware = [firmware];
      boot.initrd.extraFirmwarePaths = map (f: "gpu-unlock/${nv}/${f}") firmwareFiles;
      boot.kernelParams = [
        "gpu_unlock.targets=${config.gpuUnlock.pciAddress}"
        "gpu_unlock.ad103_experimental=1"
      ];
    };
  };
}
