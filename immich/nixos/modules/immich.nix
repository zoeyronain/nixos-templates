# Immich 3.4.2 (pics.<lab-domain>; the edge proxies to <immich-ip>:2283).
# Replaces the Docker Compose stack on VM 113 (Ubuntu).
#
#   media      /data (bind mount of the host's /mnt/10tb/immich), same path as in
#              Docker, so the paths stored in the database did not change
#   database   PostgreSQL 18 + VectorChord on the unix socket (peer auth, no password),
#              set up by the upstream module; restored from VM 113's Postgres 14
#   redis      redis-immich on a unix socket
#   ML         immich-machine-learning on CPU, model cache in /var/cache/immich
#
# `settings` stays null: the server settings live in the database (admin UI), as before.
{site, ...}: {
  services.immich = {
    enable = true;
    host = "0.0.0.0";
    port = 2283;
    mediaLocation = "/data";
    environment.TZ = "America/Chicago";
    machine-learning.enable = true;
  };

  # Fixed ids so the bind-mounted library can be owned by them on the host
  # (CT uid 2283 = host uid 102283).
  users.users.immich.uid = 2283;
  users.groups.immich.gid = 2283;

  # Reverse-proxied by the edge; reachable from the LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [2283];
    }
  ];
}
