# The Lounge (web IRC client), carried over from CT 105 (Debian, 4.6.0-pre.2).
# Served by the edge (CT 802) as https://thelounge.<lab-domain> -> <thelounge-ip>:9000.
#
# State: /var/lib/thelounge (users/*.json with password hashes, logs/<user>.sqlite3
# + text logs, uploads/, storage/ (link previews), vapid.json, packages/).
# config.js is generated from the settings below and linked in at every start.
#
# Plugins and themes (giphy, prism, zenburn, zenburn-monospace) live in
# /var/lib/thelounge/packages, copied from CT 105: nixpkgs no longer packages
# Lounge plugins. Add more with `sudo -u thelounge thelounge install <pkg>`.
{site, ...}: {
  services.thelounge = {
    enable = true;
    public = false; # private: log in with the accounts in users/
    port = 9000;
    # Only what CT 105 changed from The Lounge's defaults.
    extraConfig = {
      reverseProxy = true; # behind the edge's nginx; trust X-Forwarded-For
      prefetch = true; # link previews
      prefetchStorage = true; # keep preview images locally (storage/)
      prefetchMaxImageSize = 204800; # KiB
      prefetchMaxSearchSize = 5000; # KiB
      fileUpload = {
        enable = true;
        maxFileSize = 4096000; # KiB
        baseUrl = "https://thelounge.${site.domain.lab}/uploads/";
      };
    };
  };

  # The giphy plugin reads its API key from $HOME/.thelounge/packages/giphy.json
  # rather than The Lounge's home (on CT 105 they were the same dir). Point it at
  # the copied packages/: HOME = the data dir, .thelounge -> the data dir itself.
  systemd.services.thelounge.environment.HOME = "/var/lib/thelounge";
  systemd.tmpfiles.settings."20-thelounge"."/var/lib/thelounge/.thelounge"."L+".argument = ".";

  # Reverse-proxied by the edge; reachable from the LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [9000];
    }
  ];
}
