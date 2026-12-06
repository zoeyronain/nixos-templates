# Orb sensor (orb.net), from Orb's official .deb. Orb publishes no source, only
# binary packages; this one is a single dynamically linked Go binary that needs
# nothing but glibc (patched with autoPatchelfHook). The .deb's systemd unit and
# maintainer scripts are not used: modules/orb.nix writes its own unit.
#
# To update: look up the newest amd64 version and its SHA256 in
#   https://pkgs.orb.net/stable/ubuntu/dists/orb/main/binary-amd64/Packages
# then bump `version` and `hash` (nix hash convert --to sri --hash-algo sha256 <hex>).
# On Debian Orb updates itself (orb-update.timer); here every update is a PR.
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "orb";
  version = "0.12.5";

  src = fetchurl {
    url = "https://pkgs.orb.net/stable/ubuntu/pool/main/o/orb/orb_${finalAttrs.version}_amd64.deb";
    hash = "sha256-GiawFqsLM3hVrjShVTU3c6TjG8kduT74R0wnx0/rDPI=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
  ];

  # dpkg's setup hook unpacks the .deb into the source root.
  dontConfigure = true;
  dontBuild = true;
  # Go binary: stripping can break it and saves little.
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 usr/bin/orb $out/bin/orb
    runHook postInstall
  '';

  meta = {
    description = "Orb network sensor: continuous responsiveness, reliability and speed tests";
    homepage = "https://orb.net";
    # The .deb's control file says MIT, but Orb ships no source; treat it as unfree.
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "orb";
  };
})
