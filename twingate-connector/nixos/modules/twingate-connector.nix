# Twingate Connector for the `zoeyastra` network (replaces the Ubuntu community-script
# CT 114, which ran the 1.96.0 .deb). Outbound-only: it opens no listening ports.
#
# The unit is Twingate's own twingate-connector.service from the 1.98.0 .deb (same as 1.97.0; kept
# at $pkg/share/twingate-connector/upstream.service): a DynamicUser with no
# capabilities and the same sandboxing. Compare it again when updating.
#
# Secret, root 0600, never in the Nix store:
#   /var/lib/secrets/twingate-connector.env   TWINGATE_NETWORK, TWINGATE_ACCESS_TOKEN,
#                                             TWINGATE_REFRESH_TOKEN (+ labels)
# The service doesn't start until it exists. Only one host may run with these
# tokens at a time.
{pkgs, ...}: let
  twingate-connector = pkgs.callPackage ../pkgs/twingate-connector.nix {};
  envFile = "/var/lib/secrets/twingate-connector.env";
in {
  nixpkgs.config.allowUnfreePredicate = pkg: (pkg.pname or "") == "twingate-connector";

  environment.systemPackages = [twingate-connector]; # twingate-connectorctl

  systemd.services.twingate-connector = {
    description = "Twingate Connector";
    wantedBy = ["multi-user.target"];
    after = ["network-online.target"];
    wants = ["network-online.target"];
    unitConfig = {
      ConditionPathExists = envFile;
      StartLimitIntervalSec = 0; # as upstream: keep retrying
    };
    environment = {
      TWINGATE_API_ENDPOINT = "/run/twingate/connector.sock";
      TWINGATE_CRASH_REPORTING_DIR = "/var/lib/twingate-connector/sentry";
    };
    serviceConfig = {
      ExecStart = "${twingate-connector}/bin/twingate-connector --systemd-watchdog";
      EnvironmentFile = envFile; # read by systemd as root before dropping privileges
      Restart = "always";
      RestartSec = 10;
      RestartPreventExitStatus = 78; # rejected for good: stay failed until fixed
      WatchdogSec = "30s";
      RuntimeDirectory = "twingate";
      StateDirectory = "twingate-connector";
      UMask = "0077";

      # Sandboxing, as upstream.
      DynamicUser = true;
      ProtectSystem = "full";
      ProtectHome = true;
      ProtectKernelLogs = true;
      ProtectKernelModules = true;
      ProtectHostname = true;
      ProtectClock = true;
      ProtectKernelTunables = true;
      RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX" "AF_NETLINK"];
      RestrictNamespaces = true;
      RestrictSUIDSGID = true;
      SystemCallArchitectures = "native";
      SystemCallFilter = [
        "~@clock @debug @module @mount @raw-io @reboot @privileged @resources @cpu-emulation @obsolete"
        "ptrace" # breakpad's crash-dump child traces the crashing process
      ];
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      RestrictRealtime = true;
      CapabilityBoundingSet = "";
      DevicePolicy = "closed";
      PrivateUsers = true;
      PrivateTmp = true;
      PrivateDevices = true;
      NoNewPrivileges = true;
    };
  };

  # The connector runs as an unprivileged DynamicUser (no CAP_NET_RAW), so ICMP to
  # resources needs unprivileged ping sockets for its (random) group. This LXC
  # defaults to "65534 65534"; CT 114 got away with that because it ran as root.
  # Only gids mapped into the unprivileged LXC (0-65535) are accepted; DynamicUser
  # gids are 61184-65519.
  boot.kernel.sysctl."net.ipv4.ping_group_range" = "0 65535";

  systemd.tmpfiles.rules = ["d /var/lib/secrets 0700 root root -"];
}
