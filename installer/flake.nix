{
  # One generic installer ISO for every VM template. It holds no secrets: boot it,
  # then scripts/install-vm.sh runs nixos-anywhere, which partitions the disk with the
  # template's disko layout and drops the host's age key in with --extra-files.
  #
  #   nix build ./installer        ->  result/iso/*.iso
  description = "NixOS installer ISO for nixos-anywhere (SSH as root with the admin key)";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs, ... }:
    {
      nixosConfigurations.installer = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
          {
            networking.hostName = "nixos-installer";
            # nixos-anywhere connects as root with the deploy key (~/.ssh/nixos-deploy); no passwords.
            services.openssh = {
              enable = true;
              settings.PasswordAuthentication = false;
            };
            users.users.root.openssh.authorizedKeys.keys = [
              "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILmnnwMAdwBPcdWUbn35JcEFy2tJkHD7XdYkdCBkwAzg nixos-deploy"
            ];
            services.qemuGuest.enable = true; # shows the DHCP address in Proxmox
            nix.settings.experimental-features = [
              "nix-command"
              "flakes"
            ];
          }
        ];
      };

      packages.x86_64-linux.default = self.nixosConfigurations.installer.config.system.build.isoImage;
    };
}
