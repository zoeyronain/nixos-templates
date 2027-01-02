# ai-bench compares Claude Code, Codex, Antigravity and the local model; ai opens the best one for a job.
{
  flake.modules.homeManager.dev = {
    pkgs,
    lib,
    ...
  }: let
    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.fileFilter (f: f.hasExt "py") ./.;
    };
    python = lib.getExe pkgs.python3;
  in {
    home.packages = [
      (pkgs.writeShellApplication {
        name = "ai-bench";
        runtimeInputs = with pkgs; [bubblewrap xdg-dbus-proxy python3 nodejs nix];
        runtimeEnv.AI_BENCH_NIXLIB = "${pkgs.path}/lib";
        text = ''exec ${python} ${src}/ai_bench.py "$@"'';
      })
      # No runtimeInputs: the tool it opens should see the normal PATH.
      (pkgs.writeShellApplication {
        name = "ai";
        text = ''exec ${python} ${src}/ai.py "$@"'';
      })
    ];
  };
}
