# Fluxer's PostgreSQL in a container of its own (Fluxer's built-in one is not started
# while FLUXER_POSTGRES_URL is set). Backups of it need no pause of Fluxer, unlike
# `fluxerd backup`, and it can be copied to another server while it runs.
#
#   data      Docker volume `fluxer-db`
#   network   `fluxer-db`, without a way out; only Fluxer is in it, no published port
#   password  secrets/fluxer-db.env: POSTGRES_PASSWORD for this server and
#             FLUXER_POSTGRES_URL for Fluxer, the same password in both
#   upgrade   a new major version needs a dump and restore, not only another image.
#             Keep it at 17 or later: `fluxerd` dumps with 17.
{config, ...}: {
  apps.secrets."fluxer-db.env" = {};

  apps.projects.fluxer-db = {
    directory = "${config.apps.home}/fluxer-db";
    composeFiles = [./fluxer-db-compose.yaml];
    secrets = ["fluxer-db.env"];
  };

  systemd.tmpfiles.settings."20-fluxer"."${config.apps.home}/fluxer-db".d = {
    user = "apps";
    group = "apps";
    mode = "0750";
  };
}
