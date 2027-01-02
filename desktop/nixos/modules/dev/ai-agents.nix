{inputs, ...}: {
  flake.modules.homeManager.dev = {pkgs, ...}: {
    home.packages = [
      # nixpkgs lags behind the releases. To bump: replace claude-code-manifest.json with
      # https://downloads.claude.ai/claude-code-releases/<version>/manifest.zst.json
      # (the newest version is at .../claude-code-releases/latest). Drop the override once
      # nixpkgs catches up.
      (pkgs.claude-code.override {
        manifest = builtins.fromJSON (builtins.readFile ./claude-code-manifest.json);
      })
      pkgs.antigravity-cli
      # Also used by Noctalia's headroom plugin.
      inputs.codex-cli.packages.${pkgs.stdenv.hostPlatform.system}.codex
      inputs.oh-my-pi.packages.${pkgs.stdenv.hostPlatform.system}.omp
    ];
  };
}
