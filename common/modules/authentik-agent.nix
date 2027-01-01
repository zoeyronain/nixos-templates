# authentik Agent, server side: log in over SSH with an authentik account.
#
# What it wires up (SSH only, no PAM password login):
#   ak-sysd        system daemon (socket /var/run/authentik/sys.sock); it checks the
#                  certificate the client's agent got from authentik.
#   sshd           AuthorizedKeysCommand = ak-sysd ssh-verify. The admin's own key in
#                  hosts/<name>/default.nix keeps working as the break-glass login.
#   NSS            libnss_authentik makes authentik users/groups exist on this host
#                  (uid/gid = the Agent connector's offsets + authentik id, home
#                  /home/<user>, shell /bin/bash).
#   join           authentik-agent-join enrolls this host once with the token in
#                  /var/lib/secrets/authentik-agent-enroll.env (sops secret
#                  secrets/authentik-agent-enroll.env, content:
#                  AK_SYS_INSECURE_ENV_TOKEN=<enrollment token>). Until that file
#                  exists nothing is joined and logins by authentik users just fail.
#
# authentik side and the desktop client are in the GitBook page security/authentik-agent.
# Imported by every server template except authentik; only the secret differs per host.
# To try another version on one host, set authentikAgent.package there.
{
  config,
  lib,
  pkgs,
  site,
  ...
}: let
  cfg = config.authentikAgent;
  ak = cfg.package;
  enrollEnv = "/var/lib/secrets/authentik-agent-enroll.env";
  domains = "/etc/authentik/domains";
  sshVerify = "/var/lib/authentik/bin/ak-sysd";
in {
  options.authentikAgent = {
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../pkgs/authentik-agent.nix {};
      defaultText = lib.literalExpression "pkgs.callPackage ../pkgs/authentik-agent.nix {}";
      description = "The authentik agent (ak-sysd, NSS and PAM modules).";
    };
    domainName = lib.mkOption {
      type = lib.types.str;
      default = "puplab";
      description = "Local label for the authentik deployment (ak-sysd domains join <label>).";
    };
    uidMin = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2000;
      description = "Lowest uid of authentik users (the Agent connector's NSS user ID offset); lower uids stay on the normal pam_unix account check.";
    };
    adminGroup = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "homelab-admins";
      description = "authentik group whose members get passwordless sudo here. null = no sudo for authentik users.";
    };
  };

  config = {
    environment.systemPackages = [ak];

    # Re-run the join when the enrollment token is replaced.
    gitops.restartUnits."authentik-agent-enroll.env" = ["authentik-agent-join.service"];

    environment.etc."authentik/config.json".text = builtins.toJSON {
      debug = false;
      inherit domains;
      runtime = "/var/run/authentik";
    };

    systemd.tmpfiles.rules = [
      "d ${domains} 0755 root root -"
      "d /var/lib/authentik 0755 root root -"
      "d /var/log/authentik 0755 root root -"
      # NSS hands every authentik user /bin/bash as the shell; NixOS has only /bin/sh.
      "L+ /bin/bash - - - - ${pkgs.bashInteractive}/bin/bash"
    ];

    systemd.services.ak-sysd = {
      description = "authentik sysd";
      wantedBy = ["multi-user.target"];
      after = ["network.target"];
      serviceConfig = {
        ExecStart = "${ak}/bin/ak-sysd agent";
        Restart = "always";
        RuntimeDirectory = "authentik";
        RuntimeDirectoryMode = "0755"; # nobody (sshd's AuthorizedKeysCommand) only needs to reach sys.sock, which ak-sysd makes 0666
      };
    };

    # /var/run is a symlink to /run, so this is the socket the config above names.
    systemd.services.authentik-agent-join = {
      description = "Join this host to authentik (ak-sysd domains join)";
      wantedBy = ["multi-user.target"];
      wants = ["network-online.target"];
      after = ["network-online.target" "ak-sysd.service"];
      requires = ["ak-sysd.service"];
      unitConfig = {
        ConditionPathExists = enrollEnv;
        # Already joined: nothing to do. (Re-join by emptying the directory.)
        ConditionDirectoryNotEmpty = "!${domains}";
        StartLimitIntervalSec = 600;
        StartLimitBurst = 10;
      };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        EnvironmentFile = enrollEnv;
        ExecStart = "${ak}/bin/ak-sysd domains join ${cfg.domainName} --authentik-url https://auth.${site.domain.id}";
        Restart = "on-failure";
        RestartSec = 15;
      };
    };

    # --- NSS ----------------------------------------------------------------------
    system.nssModules = [ak];
    system.nssDatabases = {
      passwd = lib.mkAfter ["authentik"];
      group = lib.mkAfter ["authentik"];
      shadow = lib.mkAfter ["authentik"];
    };

    # --- sshd ---------------------------------------------------------------------
    # sshd refuses an AuthorizedKeysCommand whose path has a group/world-writable
    # parent ("Unsafe AuthorizedKeysCommand"), and /nix/store is group-writable by
    # nixbld, symlinks included (sshd resolves them). So run a root-owned copy from
    # /var/lib/authentik, refreshed on every activation.
    system.activationScripts.authentikSshVerify = lib.stringAfter ["specialfs"] ''
      install -D -m 0755 -o root -g root ${ak}/bin/ak-sysd ${sshVerify}
    '';
    services.openssh = {
      authorizedKeysCommand = "${sshVerify} ssh-verify %u %k %t";
      authorizedKeysCommandUser = "nobody";
    };
    # First login creates /home/<user> (authentik users have no home otherwise).
    security.pam.services.sshd.makeHomeDir = true;

    # sshd's account check (pam_unix) denies authentik users: libnss_authentik has
    # no shadow entry for them ("Access denied ... by PAM account configuration").
    # pam_authentik answers the account step for sshd and, in the session step, ties
    # the login to the device (needed for sudo authorization). Only for uids at or
    # above the connector's NSS offset, so local users keep the normal pam_unix path.
    # No auth rule: SSH logins use the certificate, not a password.
    security.pam.services.sshd.rules = {
      account = {
        authentik-guard = {
          order = 10900;
          control = "[success=ignore default=1]";
          modulePath = "${pkgs.linux-pam}/lib/security/pam_succeed_if.so";
          args = ["quiet" "uid" ">=" (toString cfg.uidMin)];
        };
        authentik = {
          order = 10950;
          control = "sufficient";
          modulePath = "${ak}/lib/security/pam_authentik.so";
        };
      };
      session.authentik = {
        order = 10310;
        control = "[success=ok default=ignore]";
        modulePath = "${ak}/lib/security/pam_authentik.so";
      };
    };

    # Same shadow problem for sudo: even with NOPASSWD it runs the PAM account
    # stack ("Authentication service cannot retrieve authentication info"). Who may
    # sudo is decided by the sudoers rule below and by the authentik login itself, so
    # skip pam_unix's account check for authentik users.
    security.pam.services.sudo.rules.account.authentik-skip = {
      order = 10900;
      control = "sufficient";
      modulePath = "${pkgs.linux-pam}/lib/security/pam_succeed_if.so";
      args = ["quiet" "uid" ">=" (toString cfg.uidMin)];
    };

    # And for the per-user service manager (user@<uid>.service), which otherwise fails at
    # every login of an authentik user. Starting it grants nothing: it only runs for a
    # session that sshd has already accepted.
    security.pam.services.systemd-user.rules.account.authentik-skip = {
      order = 10900;
      control = "sufficient";
      modulePath = "${pkgs.linux-pam}/lib/security/pam_succeed_if.so";
      args = ["quiet" "uid" ">=" (toString cfg.uidMin)];
    };

    security.sudo.extraRules = lib.mkIf (cfg.adminGroup != null) [
      {
        groups = [cfg.adminGroup];
        commands = [
          {
            command = "ALL";
            options = ["NOPASSWD"];
          }
        ];
      }
    ];
  };
}
