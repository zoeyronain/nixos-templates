# Collabora Online (richdocuments backend) for https://office.<lab-domain>.
#
# coolwsd listens on plain HTTP :9980; TLS terminates on the edge proxy
# (edge/nixos/nginx/conf.d/office.<lab-domain>.conf). Nextcloud's richdocuments
# app points at https://office.<lab-domain> for both wopi_url and public_wopi_url.
{
  site,
  lib,
  ...
}: {
  services.collabora-online = {
    enable = true;
    port = 9980;
    settings = {
      server_name = "office.${site.domain.lab}";
      ssl = {
        enable = false;
        termination = true;
      };
      net = {
        listen = "any";
        proto = "IPv4";
        # Only the edge proxy and this host may hit the admin/convert endpoints.
        post_allow.host =
          [
            (lib.escapeRegex site.ip.edge)
            (lib.escapeRegex site.ip.nextcloud)
            ''127\.0\.0\.1''
          ]
          ++ lib.optional (site.ip ? edge-next) (lib.escapeRegex site.ip.edge-next); # a second edge during a move
      };
      # Only open documents served by our Nextcloud.
      storage.wopi = {
        "@allow" = true;
        host = ["nextcloud.${site.domain.lab}"];
      };
    };
    aliasGroups = [{host = "https://nextcloud.${site.domain.lab}:443";}];
  };

  # Reach our own public names through the edge proxy on the LAN, instead of
  # hairpinning through the router. Collabora fetches documents (WOPI) from
  # nextcloud.<lab-domain>, and Nextcloud fetches discovery from office.<lab-domain>;
  # both then arrive with this host's IP (<nextcloud-ip>).
  networking.hosts.${site.ip.edge} = [
    "nextcloud.${site.domain.lab}"
    "office.${site.domain.lab}"
  ];

  networking.firewall.allowedTCPPorts = [9980];
}
