# Elasticsearch 9.5 for Nextcloud full-text search (fulltextsearch_elasticsearch on
# the nextcloud host). Single node, HTTP on :9200 without TLS, X-Pack security on with
# the file realm only. The firewall lets only the nextcloud host reach port 9200.
#
# Not the upstream services.elasticsearch module: it targets 7.x, and its postStart
# polls the HTTP port without credentials, which never succeeds with security on.
#
# State:
#   /var/lib/elasticsearch/config     ES_PATH_CONF: rendered from the store on every
#                                     start, except elasticsearch.keystore (ES creates it)
#   /var/lib/elasticsearch/data       path.data (index `nextcloud`)
#   /var/lib/elasticsearch/snapshots  path.repo, fs snapshot repository
#   /var/log/elasticsearch            path.logs
#
# Users (file realm, ../secrets/elasticsearch-users, sops): one `name:bcrypt-hash` line
# per user. Roles are mapped below in users_roles:
#   nextcloud  role nextcloud_fts (all on nextcloud* + ingest pipelines); its password is
#              /var/lib/secrets/elasticsearch-nextcloud on the nextcloud host
#   admin      superuser; password in ../secrets/elasticsearch-admin, here at
#              /var/lib/secrets/elasticsearch-admin (root only), used by the `es` alias
{
  config,
  lib,
  pkgs,
  site,
  ...
}:
let
  elasticsearch = pkgs.callPackage ../pkgs/elasticsearch.nix { };
  stateDir = "/var/lib/elasticsearch";
  confDir = "${stateDir}/config";
  heap = "1g";

  settings = {
    "cluster.name" = "proxmox";
    "node.name" = "elasticsearch";
    "path.data" = "${stateDir}/data";
    "path.logs" = "/var/log/elasticsearch";
    "path.repo" = [ "${stateDir}/snapshots" ];
    "network.host" = "0.0.0.0";
    "http.port" = 9200;
    "transport.host" = "127.0.0.1";
    "discovery.type" = "single-node";
    "xpack.security.enabled" = true;
    "xpack.security.enrollment.enabled" = false;
    "xpack.security.http.ssl.enabled" = false;
    "xpack.security.transport.ssl.enabled" = false;
    "xpack.security.authc.realms.file.file1.order" = 0;
    "xpack.security.authc.realms.native.native1.order" = 1;
    "xpack.ml.enabled" = false;
  };
  yml = (pkgs.formats.yaml { }).generate "elasticsearch.yml" settings;

  rolesYml = pkgs.writeText "roles.yml" ''
    nextcloud_fts:
      cluster: ["monitor", "manage_ingest_pipelines"]
      indices:
        - names: ["nextcloud*"]
          privileges: ["all"]
  '';
  usersRoles = pkgs.writeText "users_roles" ''
    nextcloud_fts:nextcloud
    superuser:admin
  '';
  heapOptions = pkgs.writeText "heap.options" ''
    -Xms${heap}
    -Xmx${heap}
  '';
in
{
  nixpkgs.config.allowUnfreePredicate = pkg: lib.getName pkg == "elasticsearch";

  gitops.secretOptions = {
    elasticsearch-users = {
      owner = "elasticsearch";
      mode = "0400";
    };
    elasticsearch-admin.mode = "0400";
  };
  gitops.restartUnits.elasticsearch-users = [ "elasticsearch.service" ];

  users.groups.elasticsearch = { };
  users.users.elasticsearch = {
    isSystemUser = true;
    group = "elasticsearch";
    home = stateDir;
  };

  environment.systemPackages = [ elasticsearch ];

  systemd.services.elasticsearch = {
    description = "Elasticsearch";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    environment = {
      ES_PATH_CONF = confDir;
      ES_TMPDIR = "/tmp";
    };
    preStart = ''
      install -d -m 0750 ${confDir} ${confDir}/jvm.options.d ${stateDir}/data ${stateDir}/snapshots
      install -m 0640 ${yml} ${confDir}/elasticsearch.yml
      install -m 0640 ${elasticsearch}/config/jvm.options ${confDir}/jvm.options
      install -m 0640 ${elasticsearch}/config/log4j2.properties ${confDir}/log4j2.properties
      install -m 0640 ${heapOptions} ${confDir}/jvm.options.d/heap.options
      install -m 0640 ${rolesYml} ${confDir}/roles.yml
      install -m 0640 ${usersRoles} ${confDir}/users_roles
      install -m 0640 ${config.sops.secrets.elasticsearch-users.path} ${confDir}/users
      : > ${confDir}/role_mapping.yml
    '';
    serviceConfig = {
      ExecStart = "${elasticsearch}/bin/elasticsearch";
      User = "elasticsearch";
      Group = "elasticsearch";
      StateDirectory = "elasticsearch";
      StateDirectoryMode = "0750";
      LogsDirectory = "elasticsearch";
      PrivateTmp = true;
      LimitNOFILE = 65535;
      LimitNPROC = 4096;
      LimitAS = "infinity";
      LimitFSIZE = "infinity";
      LimitMEMLOCK = "infinity";
      TimeoutStartSec = 300;
      TimeoutStopSec = 120;
      SuccessExitStatus = 143;
      KillSignal = "SIGTERM";
      KillMode = "process";
      Restart = "on-failure";
      RestartSec = 10;
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      ReadWritePaths = [
        stateDir
        "/var/log/elasticsearch"
      ];
    };
  };

  # Port 9200 only for the nextcloud host (and this host itself, via lo).
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p tcp -s ${site.ip.nextcloud} --dport 9200 -j nixos-fw-accept
  '';
}
