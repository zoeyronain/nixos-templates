# LAN binary cache for the homelab's NixOS hosts, served by harmonia on port 5000.
#
# The admin machine builds every host's system once per commit on main
# (../../scripts/cache-build.sh), copies the closures here and pins each one as a
# profile, /nix/var/nix/profiles/cache/<host>; only then does it move the `built`
# branch to that commit. comin on the hosts follows `built`, so by the time a host
# sees a commit, everything it needs is here: it downloads instead of building.
#
# Nothing here is public: the closures contain site data (LAN addresses, domains).
#
# State:
#   /nix/var/nix/profiles/cache/<host>   pinned systems; the weekly GC drops
#                                        generations older than 14 days
#   /var/lib/secrets/cache-signing-key   signing key (sops); public half in gitops.nix
{site, ...}: {
  services.harmonia.cache = {
    enable = true;
    signKeyPaths = ["/var/lib/secrets/cache-signing-key"];
    settings = {
      bind = "[::]:5000";
      # Ahead of cache.nixos.org (40): it is on the LAN and has everything.
      priority = 30;
    };
  };

  gitops.restartUnits.cache-signing-key = ["harmonia.service"];

  # LAN only: the homelab hosts substitute from here by its LAN address, and the
  # closures name private site IPs and domains.
  firewall.allowFrom = [
    {
      source = site.lan.cidr;
      tcp = [5000];
    }
  ];
}
