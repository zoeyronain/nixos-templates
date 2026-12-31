# Git over SSH with the home Forgejo (git.<site.domain.lab>), without a port open to the
# internet: the public name points at the edge, so SSH goes straight to the host's LAN
# address and to Forgejo's own SSH server (forgejo/nixos/modules/forgejo.nix).
# The key ~/.ssh/forgejo is made by hand; its .pub goes into Forgejo's user settings.
{
  inputs,
  lib,
  ...
}: let
  site = import "${inputs.site}/site.nix";
  host = "git.${site.domain.lab}";
in {
  flake.modules.nixos.desktop = {
    # Last, or an `Include` after it (libvirt has one) would count for this host only.
    programs.ssh.extraConfig = lib.mkAfter ''
      Host ${host}
        HostName ${site.ip.forgejo}
        Port 2222
        User git
        HostKeyAlias ${host}
        IdentityFile ~/.ssh/forgejo
        IdentitiesOnly yes
    '';
  };
}
