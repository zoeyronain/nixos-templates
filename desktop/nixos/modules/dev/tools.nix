{
  flake.modules.homeManager.dev = {pkgs, ...}: {
    home.packages = with pkgs; [
      cargo
      clippy
      gcc # the linker rustc calls (`cc`)
      # Firmware reverse engineering; uefitool also provides uefiextract and uefifind.
      ghidra
      go
      ifrextractor-rs
      uefitool
      python3
      rust-analyzer
      rustc
      rustfmt
      termius
      unityhub
    ];
  };
}
