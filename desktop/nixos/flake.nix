{
  description = "zastra's NixOS desktop — dendritic flake-parts config";

  # Lets the first build pull from the extra binary caches. Your Nix daemon
  # must trust them (see README) or they are ignored.
  nixConfig = {
    extra-substituters = [
      "https://noctalia.cachix.org"
      "https://cache.lantian.pub/lantian"
      "https://cache.nixos-cuda.org"
      "https://devenv.cachix.org"
    ];
    extra-trusted-public-keys = [
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      "lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
      "devenv.cachix.org-1:w1cLUi8dv3hnoSPGAuibQv+f9TZLr6cv/Hm9XgU50cw="
    ];
  };

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    import-tree.url = "github:vic/import-tree";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # No `follows` on these two: their binary caches only hit with their own nixpkgs.
    noctalia.url = "github:noctalia-dev/noctalia/cachix";
    # Noctalia's own compositor (second login session next to Hyprland). No `follows`: its
    # binary cache only hits with its own nixpkgs.
    umbriel.url = "github:noctalia-dev/umbriel";
    # Noctalia's file manager. The `cachix` branch points at the latest commit in the
    # noctalia cache above; no `follows`, for the same reason as umbriel.
    luciole.url = "github:noctalia-dev/luciole/cachix";
    # Secure Boot: signs the boot files with the sbctl keys CachyOS already uses.
    lanzaboote = {
      url = "github:nix-community/lanzaboote/v1.2.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Waterfox isn't in nixpkgs; this flake packages it.
    waterfox = {
      url = "github:b1tflyyyy/waterfox-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";

    oh-my-pi.url = "github:can1357/oh-my-pi";

    # OpenAI's Codex CLI; follows its releases faster than nixpkgs. It wraps OpenAI's own binary, so nothing is
    # compiled and its binary cache is not needed.
    codex-cli = {
      url = "github:sadjow/codex-cli-nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.nixpkgs-darwin.follows = "nixpkgs";
    };

    # Proton-CachyOS as a Steam compatibility tool (see modules/gaming/steam.nix).
    proton-cachyos = {
      url = "github:Daaboulex/proton-cachyos-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Encrypted secrets, decrypted at activation (NixOS) / login (Home Manager).
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # PRIVATE: the Hyprland and Noctalia config folders (with the real monitors).
    # Needs a GitHub token for the private repo (nix-access-tokens).
    site = {
      url = "github:zoeyronain/nixos-site";
      flake = false;
    };

    # Theming from one base16 scheme (see modules/desktop/stylix.nix).
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Prebuilt nix-index database (command-not-found, comma) so nobody has to run nix-index.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # AMD Ryzen SMU tooling: the maintained ryzen_smu kernel driver (Zen 5 aware)
    # and the zensmu CLI/TUI/GUI that talks to it. Both built in modules/hardware/ryzen-smu.nix.
    ryzen-smu-src = {
      url = "github:brauliobo/ryzen_smu/v0.4.2";
      flake = false;
    };
    zensmu-src = {
      url = "github:brauliobo/zensmu";
      flake = false;
    };

    # Dev shells: `nix develop` for this repo (flake-parts module) and the
    # `devenv` CLI for other projects. Uses its own nixpkgs for cache hits.
    devenv.url = "github:cachix/devenv";
  };

  # Every .nix file under ./modules is a flake-parts module and is imported
  # automatically. Paths containing a `_`-prefixed segment are skipped.
  outputs = inputs: inputs.flake-parts.lib.mkFlake {inherit inputs;} (inputs.import-tree ./modules);
}
