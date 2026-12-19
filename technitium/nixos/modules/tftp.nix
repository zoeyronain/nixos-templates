# TFTP for network boot: serves netboot.xyz to PXE clients of Technitium's DHCP scope.
#
# The scope (web console > DHCP > Scopes > Default) hands UEFI clients the boot file
# `netboot.xyz-snp.efi` with "next server" = this host; ../scripts/configure-pxe.sh
# sets those two fields. Technitium gives one boot file per scope, so only UEFI is
# served by default; `netboot.xyz.kpxe` is here too for BIOS machines (change the
# scope's boot file to it). Each image is iPXE with the netboot.xyz menu built in;
# the menu itself loads from boot.netboot.xyz over HTTPS.
#
# Updating: set `version` to a newer release from
# https://github.com/netbootxyz/netboot.xyz/releases and refresh the three hashes
# (nix-prefetch-url <url>, then nix hash convert --to sri).
{
  pkgs,
  lib,
  site,
  ...
}: let
  version = "3.0.3";
  files = {
    "netboot.xyz.efi" = "sha256-Vrsh6fbXnq25R+cDGgiMmvzEiqHrmbJQLRYfCxxYaoI="; # UEFI, iPXE's own NIC drivers
    "netboot.xyz-snp.efi" = "sha256-5+d4ipSk3RcONEWQ96l7JnHKOUvoZM6d4gLD30Zcys0="; # UEFI, the firmware's NIC driver
    "netboot.xyz.kpxe" = "sha256-oauomLiaKdFlCJRw7hWnQuvDlSkjagZghGTVy2yJLZM="; # legacy BIOS
  };
  root = pkgs.linkFarm "netboot-xyz-${version}" (
    lib.mapAttrsToList (name: hash: {
      inherit name;
      path = pkgs.fetchurl {
        url = "https://github.com/netbootxyz/netboot.xyz/releases/download/${version}/${name}";
        inherit hash;
      };
    })
    files
  );
in {
  # Read-only: the root is in the Nix store.
  services.atftpd = {
    enable = true;
    inherit root;
  };

  # The nixpkgs unit starts atftpd as root (it then drops to nobody itself). Start it
  # unprivileged instead, allowed only to bind port 69: atftpd skips its own drop when
  # it isn't root.
  systemd.services.atftpd.serviceConfig = {
    DynamicUser = true;
    AmbientCapabilities = ["CAP_NET_BIND_SERVICE"];
    CapabilityBoundingSet = ["CAP_NET_BIND_SERVICE"];
    NoNewPrivileges = true;
    LockPersonality = true;
    PrivateDevices = true;
    PrivateTmp = true;
    ProtectClock = true;
    ProtectControlGroups = true;
    ProtectHome = true;
    ProtectHostname = true;
    ProtectKernelLogs = true;
    ProtectKernelModules = true;
    ProtectKernelTunables = true;
    ProtectSystem = "strict";
    RestrictAddressFamilies = [
      "AF_INET"
      "AF_INET6"
      "AF_UNIX" # syslog
    ];
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RestrictSUIDSGID = true;
  };

  # TFTP from the LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      udp = [69];
    }
  ];

  # DHCP server (Technitium). Open to every source, not just the LAN: a client asking
  # for an address has none yet and sends from 0.0.0.0. Nothing answers on it while
  # the scope is disabled.
  networking.firewall.allowedUDPPorts = [67];
}
