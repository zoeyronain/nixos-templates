# Technitium DNS Server for the LAN (<lan-cidr>). Meant to take over DNS from
# the router: point the router's DHCP "DNS server" at <technitium-ip>.
#
# Technitium keeps its configuration in its own state directory
# (/var/lib/private/technitium-dns-server, DynamicUser) and is managed in its web
# console at http://<technitium-ip>:5380. The DNS_SERVER_* variables below are read
# ONLY on the very first start, when no config exists yet; afterwards changes are
# made in the web console (or its HTTP API) and changing them here does nothing.
#
# Secret, root 0600, never in the Nix store:
#   /var/lib/secrets/technitium-admin-password   web console `admin` password
# Generated on the host before the first start; the service won't start without
# it, so Technitium never comes up with its default admin/admin login.
{site, ...}: let
  adminPasswordFile = "/var/lib/secrets/technitium-admin-password";
in {
  services.technitium-dns-server = {
    enable = true;
    openFirewall = true;
    firewallUDPPorts = [53];
    firewallTCPPorts = [53];
  };

  # Web console (HTTP): LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [5380];
    }
  ];

  systemd.services.technitium-dns-server = {
    unitConfig.ConditionPathExists = adminPasswordFile;
    serviceConfig.LoadCredential = "admin-password:${adminPasswordFile}";
    environment = {
      DNS_SERVER_DOMAIN = "technitium";
      DNS_SERVER_ADMIN_PASSWORD_FILE = "%d/admin-password";

      # Answer recursive queries for private networks only (not an open resolver).
      DNS_SERVER_RECURSION = "AllowOnlyForPrivateNetworks";

      # Upstream: Cloudflare and Quad9 over DNS-over-HTTPS; the IPs in brackets
      # bootstrap the DoH hostnames without needing DNS first.
      DNS_SERVER_FORWARDERS = "https://cloudflare-dns.com/dns-query (1.1.1.1), https://dns.quad9.net/dns-query (9.9.9.9)";
      DNS_SERVER_FORWARDER_PROTOCOL = "Https";

      # No ad blocking (the router didn't block either). To add it later, use
      # Settings > Blocking in the web console, e.g. with the Pi-hole's lists.
      DNS_SERVER_ENABLE_BLOCKING = "false";

      DNS_SERVER_LOG_USING_LOCAL_TIME = "true";
      DNS_SERVER_LOG_MAX_LOG_FILE_DAYS = "30";
      DNS_SERVER_STATS_MAX_STAT_FILE_DAYS = "365";
    };
  };

  # resolved's stub listener holds 127.0.0.53:53, which would stop Technitium from
  # binding port 53 on all addresses.
  services.resolved.settings.Resolve.DNSStubListener = "no";

  systemd.tmpfiles.rules = ["d /var/lib/secrets 0700 root root -"];
}
