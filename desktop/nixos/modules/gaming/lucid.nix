# Lucid (https://github.com/Cryptorial0/Lucid): launcher for the GTA VI compatibility
# builds (VODKA, LARP, ...) with mods and shared saves. Not in nixpkgs, so it is built here
# from the source of the pinned release. The builds it downloads are prebuilt programs;
# they run through nix-ld (libraries in vodka.nix).
#
# Its own updater is off by default and cannot replace this package: the program keeps the
# file name `lucid` (in libexec), so the updater aims at the read-only Nix store and fails.
# Under a wrapped name it would install a newer copy in ~/.local/bin instead.
# Bump: change `version`, set both hashes to lib.fakeHash, build, copy the real ones.
#
# Files: ~/.config/vi-launcher (settings), ~/.local/share/vi-launcher (saves, backups).
{
  flake.modules.nixos.desktop = {
    lib,
    pkgs,
    ...
  }: let
    libraries = with pkgs; [
      libGL
      libxkbcommon
      wayland
      libx11
      libxcursor
      libxi
      libxrandr
    ];
    # Tools it runs: downloads, GPU detection, file dialogs, links
    tools = with pkgs; [curl pciutils zenity xdg-utils];

    lucid = pkgs.rustPlatform.buildRustPackage (finalAttrs: {
      pname = "lucid";
      version = "1.3.2";

      src = pkgs.fetchFromGitHub {
        owner = "Cryptorial0";
        repo = "Lucid";
        tag = "v${finalAttrs.version}";
        hash = "sha256-Teen/4UHbDMUQ9jqA0c59z7/s8j8dmZzOcX1ipJuAdo=";
      };
      cargoHash = "sha256-Nqd4WgP6f/wneMpGKi0HPKTy8PfYj0YH0wd+MvkVMxM=";

      postPatch = ''
        substituteInPlace src/model.rs --replace-fail "auto_update: true," "auto_update: false,"
      '';

      nativeBuildInputs = [pkgs.cmake pkgs.makeWrapper pkgs.copyDesktopItems];
      # cmake is for the bundled TLS library (aws-lc), which nixpkgs would take from the system
      dontUseCmakeConfigure = true;
      preBuild = "unset AWS_LC_SYS_USE_SYSTEM";
      # Its tests open windows and use the network and home folder.
      doCheck = false;

      postInstall = ''
        mkdir -p $out/libexec/lucid
        mv $out/bin/lucid $out/libexec/lucid/lucid
        makeWrapper $out/libexec/lucid/lucid $out/bin/lucid \
          --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath libraries} \
          --suffix PATH : ${lib.makeBinPath tools}
        install -Dm644 icon.svg $out/share/icons/hicolor/scalable/apps/lucid.svg
      '';

      desktopItems = [
        (pkgs.makeDesktopItem {
          name = "lucid";
          desktopName = "Lucid";
          comment = "Game launcher and mod manager";
          exec = "lucid";
          icon = "lucid";
          categories = ["Game"];
          startupWMClass = "lucid";
        })
      ];

      meta = {
        description = "Launcher, mod manager and save manager for GTA VI compatibility builds";
        homepage = "https://github.com/Cryptorial0/Lucid";
        mainProgram = "lucid";
        platforms = ["x86_64-linux"];
      };
    });
  in {
    environment.systemPackages = [lucid];
  };
}
