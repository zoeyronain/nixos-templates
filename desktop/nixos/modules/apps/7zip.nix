# 7-Zip and RAR command-line tools; the file managers use them for .rar files.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = [
      pkgs._7zz-rar # plain _7zz can't unpack RAR; Luciole calls 7zz for encrypted ones
      pkgs.rar # rar and unrar; Ark needs them for RAR
    ];
  };
}
