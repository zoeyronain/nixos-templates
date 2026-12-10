# Amazon Corretto 17, 21 and 25. Their `java` binaries would collide on PATH, so 25 is
# the default (`java`, JAVA_HOME) and all three have a fixed path under ~/.jdks to
# point an IDE, launcher or server at.
{
  flake.modules.homeManager.dev = {
    lib,
    pkgs,
    ...
  }: {
    programs.java = {
      enable = true;
      package = pkgs.corretto25;
    };

    home.file = lib.listToAttrs (map (v: {
      name = ".jdks/corretto-${v}";
      value.source = pkgs."corretto${v}".home;
    }) ["17" "21" "25"]);
  };
}
