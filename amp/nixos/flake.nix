{
  description = "amp: CubeCoders AMP (NixOS VM + Home Manager)";

  inputs = {
    # Same pin as ../../edge/nixos.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nix-cachyos-kernel.url = "github:xddxdd/nix-cachyos-kernel/release";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Unofficial AMP package + NixOS module (native ADS, nix-ld for AMP's
    # downloaded binaries). Built against our nixpkgs.
    nix-amp = {
      url = "github:whitestrake/nix-amp";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # PRIVATE: LAN addresses, domains, the edge's vhosts. Hosts fetch it with
    # secrets/nix-access-tokens; see ../../README.md.
    site = {
      url = "github:zoeyronain/nixos-site";
      flake = false;
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Disk layout for installs with nixos-anywhere (../../common/modules/disk.nix).
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pull-based deployment from the public repo (../../common/modules/gitops.nix).
    comin = {
      url = "github:nlewo/comin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    nix-cachyos-kernel,
    home-manager,
    nix-amp,
    site,
    sops-nix,
    comin,
    disko,
    ...
  }: let
    # Admin login on the box. Home Manager config lives in ./home/default.nix.
    username = "zastra";
  in {
    nixosConfigurations.amp = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = {
        inherit username nix-cachyos-kernel nix-amp;
        site = import "${site}/site.nix";
      };
      modules = [
        ./hosts/amp
        sops-nix.nixosModules.sops
        comin.nixosModules.comin
        {nixpkgs.overlays = [comin.overlays.default];} # the module takes pkgs.comin
        ../../common/modules/gitops.nix
        {gitops.secretsDir = ./secrets;}
        ./modules/kernel.nix
        disko.nixosModules.disko
        ../../common/modules/disk.nix
        nix-amp.nixosModules.default
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.extraSpecialArgs = {
            inherit username;
            site = import "${site}/site.nix";
          };
          home-manager.users.${username} = import ./home;
        }
      ];
    };
  };
}
