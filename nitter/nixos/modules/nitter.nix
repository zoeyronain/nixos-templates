# Nitter for x.<lab-domain> (proxied by the edge, CT 802). Replaces CT 109 (Ubuntu,
# source build in /home/nitter/nitter). Settings are carried over from its nitter.conf.
#
# Secrets (root 0600, never in the store):
#   /var/lib/secrets/nitter-sessions.jsonl  X account session(s), passed in with
#                                           LoadCredential by the upstream module
#   /var/lib/private/nitter/hmac            hmacKey for signed media URLs; the module
#                                           generates one if missing (migrated here)
# The cache is a local Redis (services.redis.servers.nitter, 127.0.0.1:6379).
{
  config,
  pkgs,
  site,
  ...
}: let
  nitter = pkgs.callPackage ../pkgs/nitter.nix {};
in {
  services.nitter = {
    enable = true;
    package = nitter;
    sessionsFile = "/var/lib/secrets/nitter-sessions.jsonl";
    redisCreateLocally = true;

    server = {
      hostname = "https://x.${site.domain.lab}";
      title = "nitter";
      address = "0.0.0.0";
      port = 8080;
      https = true;
      httpMaxConnections = 100;
    };

    cache = {
      listMinutes = 240;
      rssMinutes = 10;
      redisHost = "localhost";
      redisPort = 6379;
      redisConnections = 20;
      redisMaxConnections = 30;
    };

    config.base64Media = false;

    preferences = {
      theme = "Nitter";
      replaceTwitter = "nitter.net";
      replaceYouTube = "piped.video";
      replaceReddit = "teddit.net";
      proxyVideos = true;
      hlsPlayback = false;
      infiniteScroll = false;
    };

    # Options the module doesn't model, as in the old nitter.conf.
    settings = {
      Cache.redisPassword = "";
      Config = {
        enableRSS = true;
        enableRSSUserTweets = true;
        enableRSSUserReplies = true;
        enableRSSUserMedia = true;
        enableRSSUserArticles = true;
        enableRSSSearch = true;
        enableRSSList = true;
        enableDebug = false;
        proxy = "";
        proxyAuth = "";
        apiProxy = "";
        disableTid = false;
        maxConcurrentReqs = 2;
        maxRetries = 1;
        retryDelayMs = 150;
      };
    };
  };

  # Don't start (and generate a fresh hmac) before the migration puts the secrets in place.
  systemd.services.nitter.unitConfig.ConditionPathExists = "/var/lib/secrets/nitter-sessions.jsonl";

  systemd.tmpfiles.rules = ["d /var/lib/secrets 0700 root root -"];

  # Reverse-proxied by the edge; reachable from the LAN only.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [config.services.nitter.server.port];
    }
  ];
}
