# TREK (https://github.com/liketrek/TREK), built like its Dockerfile: the npm
# workspaces shared, client and server, then the server's production dependencies
# only, with the client served from server/public.
#
# Install scripts stay off, as upstream does (`npm ci --ignore-scripts`). The one native
# module, better-sqlite3, has no install script anyway: it ships prebuilt binaries and
# loads them first. Those are deleted here and the module is compiled from its bundled
# SQLite with node-gyp against this Node, so nothing downloaded runs as native code.
#
# State lives outside the store: server/data -> /var/lib/trek/data and
# server/uploads -> /var/lib/trek/uploads (see modules/trek.nix).
#
# To update: bump `version`, set `hash` and `npmDepsHash` to lib.fakeHash, build, and
# copy the hashes nix reports.
{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  nodejs_24,
  python3,
  stateDir ? "/var/lib/trek",
}:

buildNpmPackage (finalAttrs: {
  pname = "trek";
  version = "5.2.2";

  src = fetchFromGitHub {
    owner = "liketrek";
    repo = "TREK";
    tag = "v${finalAttrs.version}";
    hash = "sha256-/ysj/fNyZHtNaw7usBgu6xGNmWKb+/bqbnAE1fvzqkA=";
  };

  npmDepsHash = "sha256-kfnnB1o3miI4VFaQXJA4if18cH56wIA62m7et+A9FyM=";
  nodejs = nodejs_24;

  # Nothing for `npm rebuild` to do: better-sqlite3 is compiled in installPhase.
  npmRebuildFlags = [ "--ignore-scripts" ];

  nativeBuildInputs = [ python3 ];

  buildPhase = ''
    runHook preBuild
    # npmConfigHook patches only the root node_modules, not the workspaces' own.
    patchShebangs --build shared/node_modules client/node_modules server/node_modules
    export APP_VERSION=${finalAttrs.version}
    npm run build --workspace=shared
    npm run build --workspace=client
    NODE_OPTIONS=--max-old-space-size=4096 npm run build --workspace=server
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    # Production dependencies of the server only, offline from the same npm cache.
    rm -rf node_modules client/node_modules server/node_modules shared/node_modules
    npm ci --workspace=server --omit=dev --ignore-scripts

    ( cd node_modules/better-sqlite3
      rm -rf prebuilds
      node ${nodejs_24}/lib/node_modules/npm/node_modules/node-gyp/bin/node-gyp.js \
        rebuild --release --nodedir=${nodejs_24}
      rm -rf build/Release/obj.target build/Release/.deps deps/sqlite3/*.c build/deps )

    app=$out/lib/trek
    mkdir -p $app/server/scripts $app/shared $app/server/public
    cp -a package.json node_modules $app/
    cp -a shared/package.json shared/dist $app/shared/
    cp -a server/package.json server/dist server/assets server/tsconfig.json server/reset-admin.js $app/server/
    [ -d server/node_modules ] && cp -a server/node_modules $app/server/
    cp -a server/scripts/migrate-encryption*.ts $app/server/scripts/
    cp -a wiki $app/
    cp -a client/dist/. $app/server/public/
    [ -d client/public/fonts ] && cp -a client/public/fonts $app/server/public/

    # Workspace links to packages that are not shipped (client) would dangle.
    find $app/node_modules -xtype l -delete

    ln -s ${stateDir}/data $app/server/data
    ln -s ${stateDir}/uploads $app/server/uploads

    runHook postInstall
  '';

  passthru.nodejs = nodejs_24;

  meta = {
    description = "Self-hosted travel planner";
    homepage = "https://github.com/liketrek/TREK";
    license = lib.licenses.agpl3Only;
    platforms = lib.platforms.linux;
  };
})
