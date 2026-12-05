{
  description = "incus: Incus (containers + VMs) with the web UI (NixOS + Home Manager)";

  inputs = {
    # Same pin as ../../technitium/nixos (incus-lts 7.0.2, incus-ui-canonical 0.23.1.1).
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

    # Disk layout for installs with nixos-anywhere (modules/disk.nix).
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Pull-based deployment from the public repo (modules/gitops.nix).
    comin = {
      url = "github:nlewo/comin";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, home-manager, site, sops-nix, comin, disko, ... }:
    let
      # Admin login on the box. Home Manager config lives in ./home/default.nix.
      username = "zastra";
      mkIncus =
        extraModules:
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = {
          inherit username;
          site = import "${site}/site.nix";
        };
          modules = [
            ./hosts/incus
            sops-nix.nixosModules.sops
            comin.nixosModules.comin
            ./modules/gitops.nix
          disko.nixosModules.disko
          ./modules/disk.nix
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
          ]
          ++ extraModules;
        };
    in
    {
      # Proxmox VM image (system.build.VMA) and plain local test VM (system.build.vm).
      nixosConfigurations.incus = mkIncus [ ];
      # Local VM on the desktop: raw NVMe as the storage pool + AMD iGPU passthrough.
      # Only its system.build.vm is meant to be used (see hosts/incus/desktop.nix).
      nixosConfigurations.incus-desktop = mkIncus [ ./hosts/incus/desktop.nix ];
    };
}
