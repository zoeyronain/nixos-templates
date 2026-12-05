# Twingate Connector, from Twingate's official apt repository (nixpkgs only
# packages the Twingate *client*). The .deb holds two prebuilt binaries
# (twingate-connector, twingate-connectorctl) that link libsystemd and libstdc++;
# autoPatchelfHook points them at the Nix store.
#
# Updating: find the new version's Filename and SHA256 in
#   https://packages.twingate.com/apt/Packages   (Package: twingate-connector, amd64)
# and change `version`, `url` and `sha256` below.
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  systemdLibs,
}:
stdenv.mkDerivation rec {
  pname = "twingate-connector";
  version = "1.97.0";

  src = fetchurl {
    url = "https://packages.twingate.com/apt/files/ver_FlkGk/twingate-connector-x86_64.deb";
    sha256 = "97d0d25821e6e7eee62150d3388e9bf1bed76969e91dad1b82b05367d35ae9ec";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
  ];
  buildInputs = [
    systemdLibs
    stdenv.cc.cc.lib
  ];

  unpackPhase = ''
    runHook preUnpack
    dpkg-deb -x $src .
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 usr/bin/twingate-connector    $out/bin/twingate-connector
    install -Dm755 usr/bin/twingate-connectorctl $out/bin/twingate-connectorctl
    # Upstream unit, for reference only (the NixOS module defines its own).
    install -Dm644 usr/lib/systemd/system/twingate-connector.service \
      $out/share/twingate-connector/upstream.service
    runHook postInstall
  '';

  meta = {
    description = "Twingate Connector";
    homepage = "https://www.twingate.com/docs/connectors";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "twingate-connector";
  };
}
