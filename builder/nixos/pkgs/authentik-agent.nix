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
  version = "0.75.2";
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
      (fetchPkg "authentik-cli" "sha256-AjapMILPrYLG5qUgB5onVZJczWNwtgwkShyE7S5UMlM=")
      (fetchPkg "authentik-sysd" "sha256-/fx7odILx4J8MlSpkpbpZzjd52KHQGWqq7thXKKvdYQ=")
      (fetchPkg "libnss-authentik" "sha256-Nr7u/yBUJlsB9IFm7lWcH9/87mOi0CJ6GIM7BO3Vp4o=")
      (fetchPkg "libpam-authentik" "sha256-pt+OEsnntID/mFNinkiq4pBmN2v/q+AHXl+bed2V7ZA=")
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
