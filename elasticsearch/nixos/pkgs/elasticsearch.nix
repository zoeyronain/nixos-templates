# Elasticsearch from Elastic's release tarball. nixpkgs only has 7.17 (EOL), and the
# index on CT 108 was written by 9.5, which 7.x cannot open.
#
# - Runs on nixpkgs' JDK 25 (ES_JAVA_HOME) instead of the bundled JDK, which would
#   need patching. 9.x supports any JDK from 21 on.
# - The machine-learning native binaries (x-pack-ml/platform) are left out:
#   modules/elasticsearch.nix sets xpack.ml.enabled = false.
# - The few native libraries in lib/platform are patched with autoPatchelfHook.
#
# To update: bump `version`, set `hash` to lib.fakeHash, build, copy what nix
# reports (or: nix-prefetch-url <url>, then nix hash convert --to sri --hash-algo sha256).
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  jdk25_headless,
  zlib,
  coreutils,
  gnugrep,
  util-linux,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "elasticsearch";
  version = "9.5.5";

  src = fetchurl {
    url = "https://artifacts.elastic.co/downloads/elasticsearch/elasticsearch-${finalAttrs.version}-linux-x86_64.tar.gz";
    hash = "sha256-Gvb4A3dAek1WacNK6fId2jPzZp/XL/5PPlpbSdh4aLY=";
  };

  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [
    stdenv.cc.cc.lib
    zlib
  ];

  dontBuild = true;
  dontConfigure = true;

  installPhase = ''
    runHook preInstall
    rm -rf jdk modules/x-pack-ml/platform logs
    mkdir -p $out
    cp -R bin config lib modules plugins LICENSE.txt NOTICE.txt $out/
    runHook postInstall
  '';

  # ES_HOME is derived from the script's own path (the store); config, data, logs
  # and tmp come from ES_PATH_CONF and elasticsearch.yml, all outside it. The tools
  # find their CLI by their own file name, so instead of wrapping them, every script
  # gets the JDK and PATH from elasticsearch-env, which they all source.
  postFixup = ''
    substituteInPlace $out/bin/elasticsearch-env \
      --replace-fail 'CDPATH=""' 'CDPATH=""
    ES_JAVA_HOME="''${ES_JAVA_HOME:-${jdk25_headless}}"
    export PATH="${
      lib.makeBinPath [
        coreutils
        gnugrep
        util-linux
      ]
    }''${PATH:+:$PATH}"'
  '';

  meta = {
    description = "Distributed RESTful search engine";
    homepage = "https://www.elastic.co/elasticsearch";
    license = with lib.licenses; [
      elastic20
      agpl3Only
    ];
    sourceProvenance = with lib.sourceTypes; [
      binaryBytecode
      binaryNativeCode
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "elasticsearch";
  };
})
