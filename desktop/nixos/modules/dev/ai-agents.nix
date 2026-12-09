{inputs, ...}: {
  flake.modules.homeManager.dev = {pkgs, ...}: {
    home.packages = [
      pkgs.claude-code
      pkgs.antigravity-cli
      inputs.oh-my-pi.packages.${pkgs.stdenv.hostPlatform.system}.omp
    ];
  };
}
