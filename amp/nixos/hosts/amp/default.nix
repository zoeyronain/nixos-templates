{
  pkgs,
  site,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/amp.nix
    ../../../../common/modules/authentik-agent.nix
  ];

  networking.hostName = "amp";

  # Static address on the VM's virtio NIC: .96, taken over from the retired Debian
  # VM 145 at cutover (2026-12-05); it was .97 while both ran.
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-lan" = {
    matchConfig.Name = "en*";
    address = ["${site.ip.amp}/${toString site.lan.prefixLength}"];
    gateway = [site.lan.gateway];
    dns = [site.lan.dns "1.1.1.1"]; # the second one answers while the house DNS server is down
  };

  environment.systemPackages = with pkgs; [
    unzip
    wget
    zip
    htop
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
