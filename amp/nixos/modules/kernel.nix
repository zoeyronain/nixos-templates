{
  lib,
  pkgs,
  nix-cachyos-kernel,
  ...
}: let
  kernel = pkgs.cachyosKernels.linux-cachyos-server-lto.override {
    processorOpt = "zen4"; # mkCachyKernel names it zen4 (MZEN4); pve is a 9900X (Zen 5, AVX-512)
    lto = "thin";
    kcfi = false;
    # The server preset asks for "none", but kernel 7.x only offers no-preemption on
    # arches that can't preempt (ARCH_NO_PREEMPT); x86 silently got full preemption.
    # Lazy is upstream's server replacement: close to none for throughput.
    preemptType = "lazy";

    structuredExtraConfig = with lib.kernel; {
      # --- Guest CPU & Virtualization ---
      NR_CPUS = lib.mkForce (option (freeform "16")); # VM 812 has 8 vCPUs (12 max on CCD0)
      MAXSMP = lib.mkForce no; # MAXSMP forces NR_CPUS=8192 and overrides the line above
      HYPERVISOR_GUEST = lib.mkForce yes;
      PARAVIRT = lib.mkForce yes;
      KVM_GUEST = lib.mkForce yes;

      # --- Strip Bare-Metal GPUs (VM uses std/bochs/virtio-gpu display only) ---
      DRM_AMDGPU = lib.mkForce no;
      DRM_RADEON = lib.mkForce no;
      DRM_NOUVEAU = lib.mkForce no;
      DRM_I915 = lib.mkForce no;
      DRM_XE = lib.mkForce no;

      # --- Strip Bare-Metal Audio, Wireless, Bluetooth & Media ---
      SOUND = lib.mkForce no;
      WIRELESS = lib.mkForce no;
      WLAN = lib.mkForce no;
      BT = lib.mkForce no;
      MEDIA_SUPPORT = lib.mkForce no;
      NFC = lib.mkForce no;

      # --- Strip Bare-Metal Storage, RAID & Physical NIC Vendors ---
      MD = lib.mkForce no; # Software RAID / dm-raid (Proxmox handles storage)
      ATA = lib.mkForce no; # Physical SATA/PATA (VM uses virtio-blk / virtio-scsi)
      NVME_CORE = lib.mkForce no; # Physical NVMe (VM uses virtio-blk)
      # ...but these select NVME_CORE back on, so they go too:
      BLK_DEV_NVME = lib.mkForce no; # PCIe NVMe driver
      NVME_TCP = lib.mkForce no; # NVMe over TCP/FC/RDMA (they pull in NVME_FABRICS)
      NVME_FC = lib.mkForce no;
      NVME_RDMA = lib.mkForce no;
      NVME_TARGET = lib.mkForce no; # serving NVMe to others
      NET_VENDOR_INTEL = lib.mkForce no;
      NET_VENDOR_REALTEK = lib.mkForce no;
      NET_VENDOR_BROADCOM = lib.mkForce no;
      SCSI_BNX2_ISCSI = lib.mkForce no; # Broadcom iSCSI/FCoE: select NET_VENDOR_BROADCOM
      SCSI_BNX2X_FCOE = lib.mkForce no;
      NET_VENDOR_MELLANOX = lib.mkForce no;
      MLX4_INFINIBAND = lib.mkForce no; # selects NET_VENDOR_MELLANOX
      NET_VENDOR_MARVELL = lib.mkForce no;

      # --- Strip Bare-Metal Laptop/Desktop Peripherals & Sensors ---
      HID_SUPPORT = lib.mkForce no;
      INPUT_JOYSTICK = lib.mkForce no;
      INPUT_TOUCHSCREEN = lib.mkForce no;
      ACPI_BATTERY = lib.mkForce no;
      ACPI_AC = lib.mkForce no;
      THUNDERBOLT = lib.mkForce no;
      IIO = lib.mkForce no;
      CHROME_PLATFORMS = lib.mkForce no;
      X86_PLATFORM_DEVICES = lib.mkForce no;
      DRM_GMA500 = lib.mkForce no; # old Intel GPU driver; selects X86_PLATFORM_DEVICES
    };
  };
in {
  nixpkgs.overlays = [nix-cachyos-kernel.overlays.pinned];

  boot.kernelPackages = pkgs.linuxKernel.packagesFor kernel;

  # NixOS's default initrd modules include dm_mod (for LVM), but MD = no above also
  # drops device-mapper, so the initrd build failed ("Module dm_mod not found").
  # amp has no LVM (plain ESP + ext4), so skip the defaults.
  boot.initrd.includeDefaultModules = false;

  # Only load the minimal VirtIO modules needed by VM 812's initrd
  boot.initrd.availableKernelModules = lib.mkForce [
    "virtio_pci"
    "virtio_blk"
    "virtio_scsi"
    "virtio_net"
    "ext4"
    "sd_mod"
  ];

  # Appends cleanly to hosts/amp/hardware-configuration.nix without conflicting
  fileSystems."/".options = lib.mkAfter ["noatime" "nodiratime" "commit=15"];

  # Keep JVM heaps in physical RAM without zram compression latency
  zramSwap.enable = false;

  # Raise descriptor & process limits for ADS + 4 Java instances (Velocity, Vanilla, Hardcore, FTB)
  systemd.settings.Manager = {
    DefaultLimitNOFILE = 1048576;
    DefaultLimitNPROC = 65536;
  };
  security.pam.loginLimits = [
    {
      domain = "*";
      type = "soft";
      item = "nofile";
      value = "1048576";
    }
    {
      domain = "*";
      type = "hard";
      item = "nofile";
      value = "1048576";
    }
  ];

  boot.kernel.sysctl = {
    # --- TCP & BBRv3 (Minecraft Java TCP, Velocity proxy, AMP ADS/SFTP) ---
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
    "net.ipv4.tcp_fastopen" = 3;
    "net.ipv4.tcp_slow_start_after_idle" = 0;
    "net.ipv4.tcp_mtu_probing" = 1;

    # --- UDP & Socket Buffers (Future ATS/SteamCMD servers & query ports) ---
    "net.core.rmem_default" = 1048576;
    "net.core.rmem_max" = 16777216;
    "net.core.wmem_default" = 1048576;
    "net.core.wmem_max" = 16777216;
    "net.ipv4.udp_rmem_min" = 16384;
    "net.ipv4.udp_wmem_min" = 16384;

    # --- Packet Backlog & Connection Queues ---
    "net.core.netdev_max_backlog" = 16384;
    "net.core.somaxconn" = 4096;

    # --- Memory & Filesystem (4 concurrent Corretto 21/25 JVMs, ~23 GB total heap at cutover) ---
    "vm.max_map_count" = 1048576;
    "vm.swappiness" = 1;
    "vm.dirty_background_ratio" = 5;
    "vm.dirty_ratio" = 15;
    "fs.inotify.max_user_watches" = 524288;
    "fs.inotify.max_user_instances" = 8192;
    "fs.file-max" = 2097152;
  };
}
