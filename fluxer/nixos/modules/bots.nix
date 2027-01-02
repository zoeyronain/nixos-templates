# The bots and small services that ran next to Fluxer on VM 117, now on rootless
# Docker under /srv/apps. Each keeps its own repo and compose file (copied from
# VM 117 by scripts/copy-apps.sh, with the images it had built), and the secret
# files the compose files read become links to sops-decrypted files:
#
#   project        dir (/srv/apps/...)    secrets                              ports
#   fluxy          fluxy                  .env -> fluxy.env                    4000
#   bifrost        bifrost                .env -> bifrost.env                  9092
#   pluralkit      PluralKit              config.json -> pluralkit-config.json 5000, 8090
#                                         .env -> pluralkit.env                (edge only)
#                                         database: shared server (postgres-home.nix)
#   fishingbucket  FishingBucket (+ FishingBucketWebsite as build context)
#                                         config -> fishingbucket-config.json  5005, 3000
#   sentinel       sentinel               -                                    8088
#   arcane         (compose below)        arcane.env                           -
#
# VM 117's ~/FishingBucket-bot (a newer checkout that crash-loops on
# "Command 'upload cdn' not found") and ~/PluralKit-old are not carried over.
{
  config,
  pkgs,
  site,
  ...
}: let
  home = config.apps.home;
  lan = site.lan.cidr;

  # Non-secret settings FishingBucket's compose reads from its .env.
  fishingbucketEnv = pkgs.writeText "fishingbucket.env" ''
    CONFIG_PATH=/run/secrets/fishingbucket-config.json
    DATA_PATH=./data
    RUNTIME_PATH=./runtime
    TZ=America/Chicago
    api_port=5005
    WEBSITE_PATH=${home}/FishingBucketWebsite
    DASHBOARD_PORT=3000
    DASHBOARD_ORIGIN=https://blahajproxy.${site.domain.mc}
  '';

  arcaneCompose = (pkgs.formats.yaml {}).generate "arcane-compose.yaml" {
    name = "arcane";
    services.arcane-edge-agent = {
      image = "ghcr.io/getarcaneapp/agent:latest";
      container_name = "arcane-edge-agent";
      restart = "unless-stopped";
      env_file = ["/run/secrets/arcane.env"];
      volumes = [
        "/run/user/${toString config.apps.uid}/docker.sock:/var/run/docker.sock"
        "arcane-data:/app/data"
      ];
    };
    volumes.arcane-data = {};
  };

  link = target: {
    "L+".argument = target;
  };
  dir = {
    d = {
      user = "apps";
      group = "apps";
      mode = "0750";
    };
  };
in {
  apps.secrets = {
    "fluxy.env" = {};
    "bifrost.env" = {};
    "pluralkit-config.json".format = "json";
    # Dashboard: compose profile, addresses, ports, OAuth client id and secret.
    "pluralkit.env" = {};
    # FishingBucket's container runs as uid 1000.
    "fishingbucket-config.json" = {
      format = "json";
      containerUid = 1000;
    };
    "arcane.env" = {};
  };

  apps.projects = {
    fluxy = {
      directory = "${home}/fluxy";
      secrets = ["fluxy.env"];
    };
    bifrost = {
      directory = "${home}/bifrost";
      secrets = ["bifrost.env"];
    };
    pluralkit = {
      directory = "${home}/PluralKit";
      composeFiles = ["${home}/PluralKit/docker-compose.yml" ./pluralkit-compose.yaml];
      envFiles = ["/run/secrets/pluralkit.env" "/run/secrets/postgres-home.env"];
      secrets = ["pluralkit-config.json" "pluralkit.env" "postgres-home.env"];
    };
    fishingbucket = {
      directory = "${home}/FishingBucket";
      secrets = ["fishingbucket-config.json"];
    };
    sentinel.directory = "${home}/sentinel";
    arcane = {
      directory = "${home}/arcane";
      composeFiles = [arcaneCompose];
      secrets = ["arcane.env"];
    };
  };

  systemd.tmpfiles.settings."20-bots" = {
    "${home}/arcane" = dir;
    "${home}/fluxy" = dir;
    "${home}/bifrost" = dir;
    "${home}/PluralKit" = dir;
    "${home}/FishingBucket" = dir;
    "${home}/FishingBucketWebsite" = dir;
    "${home}/sentinel" = dir;
    "${home}/fluxy/.env" = link "/run/secrets/fluxy.env";
    "${home}/bifrost/.env" = link "/run/secrets/bifrost.env";
    "${home}/PluralKit/config.json" = link "/run/secrets/pluralkit-config.json";
    "${home}/PluralKit/.env" = link "/run/secrets/pluralkit.env";
    "${home}/FishingBucket/.env" = link "${fishingbucketEnv}";
  };

  # PluralKit fills an empty database by itself and starts as a new, empty bot.
  systemd.user.services.compose-pluralkit.serviceConfig.ExecStartPre = "${config.apps.postgresHome.needs} pluralkit systems 1";

  # Bot web/API ports: LAN only (the edge proxies fluxy, bifrost, FishingBucket).
  firewall.allowFrom = [
    {
      source = lan;
      tcp = [
        3000
        4000
        5005
        8088
        9092
      ];
    }
    # PluralKit's API and dashboard: only the edge.
    {
      source = site.ip.edge;
      tcp = [5000 8090];
    }
  ];
}
