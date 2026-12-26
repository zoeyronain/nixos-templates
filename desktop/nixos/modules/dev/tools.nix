{
  flake.modules.homeManager.dev = {pkgs, ...}: {
    home.packages = with pkgs; [
      cargo
      gcc # the linker rustc calls (`cc`)
      # Firmware reverse engineering; uefitool also provides uefiextract and uefifind.
      ghidra
      go
      ifrextractor-rs
      uefitool
      python3
      rustc
      termius
      unityhub
    ];
  };
}
