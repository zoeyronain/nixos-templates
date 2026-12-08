{
  flake.modules.homeManager.dev = {pkgs, ...}: {
    programs.vscode.enable = true;
    home.packages = [pkgs.antigravity-ide];
  };
}
