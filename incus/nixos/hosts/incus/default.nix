{
  lib,
  pkgs,
  username,
  site,
  ...
}: let
  # pve's big disk over NFS; see fileSystems."/mnt/10tb" below.
  pveTenTB = {
    device = "${site.ip.pve}:/mnt/10tb";
    fsType = "nfs";
    options = [
      "nfsvers=4.2"
      "_netdev"
      "nofail"
      "timeo=900"
      "retrans=5"
      "x-systemd.mount-timeout=30s"
    ];
  };
in {
  imports = [
    ./hardware-configuration.nix
    ../../modules/incus.nix
    ../../modules/firewall.nix
  ];

  networking.hostName = "incus";
  time.timeZone = "America/Chicago";
  i18n.defaultLocale = "en_US.UTF-8";

  # LAN: the NIC is enslaved to br0, so Incus instances using the `lan` profile sit
  # directly on <lan-cidr> next to the host. The host takes its address from
  # DHCP on br0 until it is placed; then pin it (static address, see README).
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network = {
    netdevs."10-br0".netdevConfig = {
      Name = "br0";
      Kind = "bridge";
    };
    networks."10-lan-uplink" = {
      matchConfig.Name = "en* eth*";
      networkConfig.Bridge = "br0";
      linkConfig.RequiredForOnline = "enslaved";
    };
    networks."20-br0" = {
      matchConfig.Name = "br0";
      networkConfig.DHCP = "ipv4";
      # The router hands out itself as NTP server but doesn't answer; use the pool.
      dhcpV4Config.UseNTP = false;
      # Static, once an address is chosen (and drop DHCP above):
      # address = [ "<lan-prefix>.X/24" ]; gateway = [ "<gateway-ip>" ]; dns = [ "<technitium-ip>" ];
      linkConfig.RequiredForOnline = "routable";
    };
  };

  # pve's big disk over NFS (export: <lan-cidr>, all_squash -> uid/gid 1000 on pve).
  # Containers get it as an Incus disk device (`disk source=/mnt/10tb path=/mnt/10tb`),
  # since unprivileged containers can't mount NFS themselves. all_squash makes every
  # write land as 1000:1000 on pve whatever the container uid, so no idmap is needed;
  # inside, files show as nobody:nogroup. nofail: the host still boots if pve is down;
  # Incus starts after remote mounts so instances don't get the empty mountpoint.
  fileSystems."/mnt/10tb" = pveTenTB;
  # (the VM variants replace fileSystems wholesale; they get it again in vmVariant below)
  systemd.services.incus = {
    after = ["remote-fs.target"];
    wants = ["remote-fs.target"];
  };

  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = ["@wheel"];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # --- Admin user -----------------------------------------------------------
  programs.zsh.enable = true;
  users.users.${username} = {
    isNormalUser = true;
    # incus-admin: full control of the local daemon over its unix socket.
    extraGroups = [
      "wheel"
      "incus-admin"
    ];
    shell = pkgs.zsh;
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHRArVi3Uo2aU2G67SIF3FB63HhK6+7gkQj1l2UGApWG"
      # PVE Scripts Local UI (added 2026-12-04 at your request). Note: wheel + passwordless
      # sudo, so this key has full root on the Incus host.
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILbBgP7MgZAdr35CqKy547oaoNuk+ylMUceLq7u0eYi3 pve-scripts-local"
    ];
  };
  security.sudo.wheelNeedsPassword = false;

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  services.qemuGuest.enable = true;

  environment.systemPackages = with pkgs; [
    vim
    git
    curl
    rsync
    jq
    btrfs-progs
  ];

  # Local test VM (`nix run .#nixosConfigurations.incus.config.system.build.vm`),
  # never used on Proxmox: user-mode networking, ports forwarded to this machine.
  virtualisation.vmVariant = {
    # proxmox-image's growpart targets /dev/sda1; the test VMs' root is an
    # unpartitioned /dev/vda.
    boot.growPartition = lib.mkForce false;
    # qemu-vm.nix turns NTP off (throwaway test VMs). Incus needs a correct clock: TLS
    # client certs made "now" elsewhere are refused as "not valid yet" if it lags.
    services.timesyncd.enable = lib.mkForce true;
    virtualisation.fileSystems."/mnt/10tb" = pveTenTB;
    virtualisation = {
      cores = 4;
      memorySize = 6144;
      diskSize = lib.mkForce 20480;
      graphics = false;
      qemu.options = ["-cpu host"]; # nested KVM for Incus VMs
      forwardPorts = [
        {
          from = "host";
          host.port = 18443;
          guest.port = 8443;
        }
        {
          from = "host";
          host.port = 2222;
          guest.port = 22;
        }
      ];
    };
  };

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
