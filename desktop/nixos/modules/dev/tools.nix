{
  flake.modules.homeManager.dev = {pkgs, ...}: {
    home.packages = with pkgs; [
      cargo
      clippy
      gcc # the linker rustc calls (`cc`)
      # Firmware reverse engineering; uefitool also provides uefiextract and uefifind.
      ghidra
      go
      fd
      ifrextractor-rs
      openssl
      uefitool
      # PyGObject is for the phone-connect plugin (noctalia.nix), which runs plain `python3`.
      (python3.withPackages (ps: [ps.pygobject3]))
      rust-analyzer
      rustc
      rustfmt
      termius
      unityhub
    ];
  };
}
