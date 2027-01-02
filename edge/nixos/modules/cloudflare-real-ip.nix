# Visitor addresses behind Cloudflare's proxy (the orange cloud).
#
# A proxied request reaches nginx from a Cloudflare address, with the visitor's
# address in the CF-Connecting-IP header. This puts it back into $remote_addr, so
# logs, X-Real-IP/X-Forwarded-For, login limits and `allow`/`deny` see the visitor.
# The header is believed only from Cloudflare's own ranges: anyone else could fake it.
# Names that are not proxied behave exactly as before.
#
# A missing range means those visitors show up with a Cloudflare address again.
{lib, ...}: let
  ranges = import ../../../common/cloudflare-ranges.nix;
in {
  services.nginx.appendHttpConfig = lib.mkBefore ''
    ${lib.concatMapStringsSep "\n" (range: "set_real_ip_from ${range};") ranges}
    real_ip_header CF-Connecting-IP;
  '';
}
