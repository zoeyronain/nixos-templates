# authentik Agent (ak, ak-sysd, libnss_authentik, pam_authentik) from the upstream release packages.
#
# Upstream builds with Rust 1.100.1 and nixpkgs is behind that, so this unpacks the
# prebuilt x86_64 Arch packages from github.com/goauthentik/platform and patches the
# ELF files. Bump `version` and the four hashes together:
#   nix store prefetch-file https://github.com/goauthentik/platform/releases/download/v<version>/<pkg>-<version>-1-x86_64.pkg.tar.zst
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  zstd,
  gnutar,
  openssl,
  dbus,
  systemd,
  linux-pam,
}: let
  version = "0.74.0";
  fetchPkg = name: hash:
    fetchurl {
      url = "https://github.com/goauthentik/platform/releases/download/v${version}/${name}-${version}-1-x86_64.pkg.tar.zst";
      inherit hash;
    };
in
  stdenv.mkDerivation {
    pname = "authentik-agent";
    inherit version;

    srcs = [
      (fetchPkg "authentik-cli" "sha256-z8rE3eFl8yn4rqI3cCGft4jL5+xGgTjiznbbpL4ZuIA=")
      (fetchPkg "authentik-sysd" "sha256-AzsrpI+PpQFGH19t7hDdVOM5gsOY5UZefxJIUnvpkd4=")
      (fetchPkg "libnss-authentik" "sha256-0bzvsiPjF8KznbvKtJOx0qgHYCcdFtoRvlMpsPQADhE=")
      (fetchPkg "libpam-authentik" "sha256-UxUZG+LtSTeVl+WMiwYFxAqpHKQqbSunTEQCPTv1VHA=")
    ];

    nativeBuildInputs = [autoPatchelfHook zstd gnutar];
    buildInputs = [stdenv.cc.cc.lib openssl dbus systemd linux-pam];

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
      runHook postInstall
    '';

    meta = {
      description = "authentik Agent: ak CLI, ak-sysd system daemon and NSS module";
      homepage = "https://github.com/goauthentik/platform";
      license = lib.licenses.mit; # the EE-licensed parts (ee/) are macOS/Windows only
      platforms = ["x86_64-linux"];
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    };
  }
