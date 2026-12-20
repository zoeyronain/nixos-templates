{
  flake.modules.nixos.base = {
    nixpkgs.config.allowUnfree = true;

    nix.settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      trusted-users = [
        "root"
        "@wheel"
      ];
      auto-optimise-store = true;
      # This flake's own nixConfig (the extra caches) is the same list the modules set
      # system-wide; accepting it stops "ignoring untrusted flake configuration setting"
      # on every nrs/nix build. Only trusted users (@wheel) can add caches the daemon uses.
      accept-flake-config = true;
    };

    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
  };
}
