# authentik Agent, client side: the `ak` CLI, the `ak-sysd` daemon and the desktop app,
# unpacked from the upstream Arch packages (github.com/goauthentik/platform), because
# upstream needs a newer Rust than nixpkgs has. Bump `version` and the hashes together.
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  wrapGAppsHook3,
  zstd,
  gnutar,
  openssl,
  dbus,
  systemd,
  gtk3,
  webkitgtk_4_1,
  libsoup_3,
  glib-networking,
  libappindicator-gtk3,
  tpm2-tss,
}: let
  version = "0.83.0";
  fetchPkg = name: hash:
    fetchurl {
      url = "https://github.com/goauthentik/platform/releases/download/v${version}/${name}-${version}-1-x86_64.pkg.tar.zst";
      inherit hash;
    };
in
  stdenv.mkDerivation {
    pname = "authentik-agent-desktop";
    inherit version;

    srcs = [
      (fetchPkg "authentik-cli" "sha256-x1t4WkN/j8F/VqEmxdEWsiglknndiRLLq6Z+2gw1yUo=")
      (fetchPkg "authentik-sysd" "sha256-pHOlBD7A3jx/r2M40+Ngj42WIyFjr+cZUENnUoXViQI=")
      (fetchPkg "authentik-agent-desktop" "sha256-PC7MVjJ45Wr/lCMSRpWtICIXBIIcSBduRHfuJkynzV8=")
    ];

    nativeBuildInputs = [autoPatchelfHook wrapGAppsHook3 zstd gnutar];
    buildInputs = [stdenv.cc.cc.lib openssl dbus systemd gtk3 webkitgtk_4_1 libsoup_3 glib-networking tpm2-tss];
    # The tray icon library is loaded at run time.
    runtimeDependencies = [libappindicator-gtk3];

    sourceRoot = ".";
    unpackPhase = ''
      for s in $srcs; do
        tar --zstd -xf "$s" --exclude='.*' --no-same-owner
      done
    '';

    dontConfigure = true;
    dontBuild = true;

    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -r usr/. $out/
      substituteInPlace $out/share/applications/authentik-agent-desktop.desktop \
        --replace-fail /usr/bin/ $out/bin/
      runHook postInstall
    '';

    preFixup = ''
      gappsWrapperArgs+=(--prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [libappindicator-gtk3]})
    '';

    meta = {
      description = "authentik Agent: ak CLI, ak-sysd daemon and desktop app";
      homepage = "https://github.com/goauthentik/platform";
      license = lib.licenses.mit;
      platforms = ["x86_64-linux"];
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
      mainProgram = "ak";
    };
  }
