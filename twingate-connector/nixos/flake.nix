{
  description = "twingate-connector: Twingate Connector for network zoeyastra (NixOS + Home Manager)";

  inputs = {
    # Same pin as ../../edge/nixos (twingate-connector packaged from the official .deb).
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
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

    # Pull-based deployment from the public repo (../../common/modules/gitops.nix).
    comin = {
      url = "github:nlewo/comin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    home-manager,
    site,
    sops-nix,
    comin,
    ...
  }: let
    # Admin login on the box. Home Manager config lives in ./home/default.nix.
    username = "zastra";
  in {
    nixosConfigurations.twingate-connector = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = {
        inherit username;
        site = import "${site}/site.nix";
      };
      modules = [
        ./hosts/twingate-connector
        sops-nix.nixosModules.sops
        comin.nixosModules.comin
        {nixpkgs.overlays = [comin.overlays.default];} # the module takes pkgs.comin
        ../../common/modules/gitops.nix
        {gitops.secretsDir = ./secrets;}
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
