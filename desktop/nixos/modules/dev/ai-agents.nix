{inputs, ...}: {
  flake.modules.homeManager.dev = {pkgs, ...}: {
    home.packages = [
      pkgs.claude-code
      inputs.oh-my-pi.packages.${pkgs.stdenv.hostPlatform.system}.omp
    ];
  };
}
