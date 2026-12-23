# Visitor addresses behind Cloudflare's proxy (the orange cloud).
#
# A proxied request reaches nginx from a Cloudflare address, with the visitor's
# address in the CF-Connecting-IP header. This puts it back into $remote_addr, so
# logs, X-Real-IP/X-Forwarded-For, login limits and `allow`/`deny` see the visitor.
# The header is believed only from Cloudflare's own ranges: anyone else could fake it.
# Names that are not proxied behave exactly as before.
#
# Ranges: https://www.cloudflare.com/ips/ (read 2026-12-23; they change rarely).
# A missing range means those visitors show up with a Cloudflare address again.
{lib, ...}: let
  ranges = [
    "173.245.48.0/20"
    "103.21.244.0/22"
    "103.22.200.0/22"
    "103.31.4.0/22"
    "141.101.64.0/18"
    "108.162.192.0/18"
    "190.93.240.0/20"
    "188.114.96.0/20"
    "197.234.240.0/22"
    "198.41.128.0/17"
    "162.158.0.0/15"
    "104.16.0.0/13"
    "104.24.0.0/14"
    "172.64.0.0/13"
    "131.0.72.0/22"
    "2400:cb00::/32"
    "2606:4700::/32"
    "2803:f800::/32"
    "2405:b500::/32"
    "2405:8100::/32"
    "2a06:98c0::/29"
    "2c0f:f248::/32"
  ];
in {
  services.nginx.appendHttpConfig = lib.mkBefore ''
    ${lib.concatMapStringsSep "\n" (range: "set_real_ip_from ${range};") ranges}
    real_ip_header CF-Connecting-IP;
  '';
}
