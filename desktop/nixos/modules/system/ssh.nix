# SSH server: key-only logins for the primary user, no root login.
{config, ...}: let
  inherit (config.my) username;
in {
  flake.modules.nixos.base = {
    services.openssh = {
      enable = true; # also opens port 22 in the firewall
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    users.users.${username}.openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHRArVi3Uo2aU2G67SIF3FB63HhK6+7gkQj1l2UGApWG"
    ];
  };
}
