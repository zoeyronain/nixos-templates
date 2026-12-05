# nginx reverse proxy that serves the existing conf.d files unchanged.
#
# The *.conf files in ../nginx/conf.d are byte-for-byte copies of the live
# server's conf.d (only active *.conf files; .old/.save/.borked/.conf.2 and the
# extension-less `<id-domain>` duplicate were left out). They are installed to
# /etc/nginx/conf.d and included inside the http {} block.
#
# Things those files expect that are NOT in the Nix store (copy them over, see
# scripts/migrate-to-edge.sh):
#   /etc/letsencrypt/live/{<id-domain>,<lab-domain>,<mc-domain>,<chat-domain>}/
#   /etc/nginx/pveproxy-ssl.pem, /etc/nginx/pveproxy-ssl.key
#   /etc/dhparam            (generated below if missing)
#   /var/www/{server,cfg,html}, /var/www/assetlinks.json
{
  config,
  lib,
  pkgs,
  site,
  ...
}:
let
  nginxUser = config.services.nginx.user;
  nginxGroup = config.services.nginx.group;

  # The vhosts live in the private site repo (they name every domain and upstream).
  confDir = site.edge.nginxConfDir;

  # Certbot DNS plugins your existing /etc/letsencrypt/renewal/*.conf use.
  # Wildcard certs (*.<id-domain>) need a DNS-01 plugin, e.g. ps.certbot-dns-cloudflare.
  # Check with: grep authenticator /etc/letsencrypt/renewal/*.conf
  certbot = pkgs.certbot.withPlugins (ps: [ ps.certbot-dns-cloudflare ]);

  # nginx runs as the unprivileged `nginx` user on NixOS, so it must be able to
  # read certbot's root-only private keys.
  fixCertPerms = pkgs.writeShellScript "letsencrypt-nginx-perms" ''
    set -eu
    for d in /etc/letsencrypt/live /etc/letsencrypt/archive; do
      if [ -d "$d" ]; then
        ${pkgs.coreutils}/bin/chgrp -R ${nginxGroup} "$d"
        ${pkgs.coreutils}/bin/chmod -R g+rX "$d"
      fi
    done
    for f in /etc/nginx/pveproxy-ssl.key /etc/nginx/pveproxy-ssl.pem; do
      if [ -e "$f" ]; then
        ${pkgs.coreutils}/bin/chown root:${nginxGroup} "$f"
        ${pkgs.coreutils}/bin/chmod 0640 "$f"
      fi
    done
  '';
in
{
  services.nginx = {
    enable = true;
    package = pkgs.nginx;

    # Run from /etc/nginx/nginx.conf so relative includes (`proxy_params`,
    # `mime.types`) resolve against /etc/nginx, and so certbot can reload.
    enableReload = true;

    # Leave the recommended* presets off: the conf.d files already set their
    # own headers/TLS options and some of the presets would clash with them.
    appendHttpConfig = ''
      include /etc/nginx/conf.d/*.conf;
    '';
  };

  environment.etc = {
    "nginx/conf.d".source = confDir;

    # Debian ships these next to nginx.conf; <id-domain>.conf and
    # nextcloud.<lab-domain>.conf include them by relative path.
    "nginx/proxy_params".text = ''
      proxy_set_header Host $http_host;
      proxy_set_header X-Real-IP $remote_addr;
      proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
      proxy_set_header X-Forwarded-Proto $scheme;
    '';
    "nginx/mime.types".source = config.services.nginx.defaultMimeTypes;
  };

  # Reload (not restart) nginx when the conf.d contents change.
  systemd.services.nginx.reloadTriggers = [ confDir ];

  systemd.services.nginx-prereqs = {
    description = "Prepare TLS files for nginx";
    wantedBy = [ "nginx.service" ];
    before = [ "nginx.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      if [ ! -s /etc/dhparam ]; then
        ${pkgs.openssl}/bin/openssl dhparam -out /etc/dhparam 2048
        chmod 0644 /etc/dhparam
      fi
      ${fixCertPerms}
    '';
  };

  # Certificate renewal with the existing certbot setup (/etc/letsencrypt).
  environment.systemPackages = [
    certbot
    config.services.nginx.package # so `nginx -t` works from a shell
  ];

  systemd.services.certbot-renew = {
    description = "Renew Let's Encrypt certificates";
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    serviceConfig.Type = "oneshot";
    # The Cloudflare token comes from sops (secrets/cloudflare.ini, linked to
    # /var/lib/secrets/cloudflare.ini); it overrides the path in the renewal
    # files, which pointed into the old server's tree.
    script = ''
      creds=()
      if [ -e /var/lib/secrets/cloudflare.ini ]; then
        creds=(--dns-cloudflare-credentials /var/lib/secrets/cloudflare.ini)
      fi
      ${certbot}/bin/certbot renew --non-interactive "''${creds[@]}" \
        --dns-cloudflare-propagation-seconds 60 \
        --deploy-hook "${fixCertPerms} && ${config.systemd.package}/bin/systemctl reload nginx.service"
    '';
  };
  systemd.timers.certbot-renew = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 03,15:17:00";
      RandomizedDelaySec = "1h";
      Persistent = true;
    };
  };

  systemd.tmpfiles.rules = [
    "d /var/www 0755 root root -"
    "d /var/www/html 0755 root root -" # ACME webroot used by the relay vhost
  ];

  networking.firewall = {
    allowedTCPPorts = [
      80
      443
    ];
    allowedUDPPorts = [ 443 ]; # HTTP/3 (QUIC)
  };
}
