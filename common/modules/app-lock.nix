# Keeps this host's app off while it runs on the rented standby server. Two running copies
# would both take changes, and one side's would be lost.
#
# - `app-lock on` stops the app and its backup and keeps them off, also through updates and
#   restarts; `app-lock off` starts them again; `app-lock status` tells.
#   talos-nixidy's scripts/switch.sh runs these during a switch.
# - After every boot, before the app starts: when home was down during the switch, nobody
#   could run `app-lock on` here. At home the app's name points to our own address, on the
#   standby to Cloudflare. So if public DNS answers with a Cloudflare address, the host
#   locks itself. Without an answer it waits: the name does not work without internet anyway.
#   `app-lock off` ends the waiting too.
#
# NEVER turn on Cloudflare's proxy for `name` while the app runs here: the next restart
# would take it for switched.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.appLock;
  dir = "/var/lib/app-lock";
  units = lib.escapeShellArgs cfg.units;
  ranges = pkgs.writeText "cloudflare-ranges" (lib.concatLines (import ../cloudflare-ranges.nix));
  tool = pkgs.writeShellApplication {
    name = "app-lock";
    runtimeInputs = [pkgs.coreutils config.systemd.package];
    text = ''
      case ''${1:-} in
        on)
          date -Is >${dir}/away
          sync ${dir}/away
          systemctl stop ${units}
          for u in ${units}; do
            ! systemctl is-active -q "$u" || { echo "$u still runs" >&2; exit 1; }
          done
          echo locked
          ;;
        off)
          rm -f ${dir}/away
          touch /run/app-lock-off
          systemctl start app-lock-check.service
          systemctl start ${units}
          echo unlocked
          ;;
        status)
          if [ -e ${dir}/away ]; then echo "locked since $(cat ${dir}/away)"; else echo unlocked; fi
          ;;
        *)
          echo "usage: app-lock on|off|status" >&2
          exit 2
          ;;
      esac
    '';
  };
in {
  options.appLock = {
    name = lib.mkOption {
      type = lib.types.str;
      example = "wiki.example.com";
      description = "The app's public name.";
    };
    units = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      example = ["phpfpm-bookstack.service"];
      description = "Units that write the app's data, and its backup timer. Not the database server.";
    };
    resolver = lib.mkOption {
      type = lib.types.str;
      default = "1.1.1.1";
      description = "A public DNS server: the one at home could still have the old answer.";
    };
  };

  config = {
    environment.systemPackages = [tool];
    systemd.tmpfiles.rules = ["d ${dir} 0755 root root -"];
    systemd.services =
      {
        app-lock-check = {
          description = "Is ${cfg.name} switched to the standby server?";
          wantedBy = ["multi-user.target"];
          wants = ["network-online.target"];
          after = ["network-online.target" "systemd-tmpfiles-setup.service"];
          before = cfg.units;
          path = [pkgs.dnsutils pkgs.grepcidr pkgs.gnugrep];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            TimeoutStartSec = "infinity";
          };
          script = ''
            while [ ! -e ${dir}/away ] && [ ! -e /run/app-lock-off ]; do
              found=$(dig +short +time=3 +tries=2 @${cfg.resolver} ${lib.escapeShellArg cfg.name} A | grep -E '^[0-9.]+$' || true)
              if [ -n "$found" ]; then
                if grepcidr -f ${ranges} <<<"$found" >/dev/null; then
                  echo "${cfg.name} points to Cloudflare: it runs on the standby server"
                  date -Is >${dir}/away
                fi
                break
              fi
              echo "no answer for ${cfg.name}, trying again"
              sleep 15
            done
          '';
        };
      }
      // lib.genAttrs (map (lib.removeSuffix ".service") (builtins.filter (lib.hasSuffix ".service") cfg.units)) (_: {
        after = ["app-lock-check.service"];
        unitConfig.ConditionPathExists = ["!${dir}/away"];
      });
    systemd.timers = lib.genAttrs (map (lib.removeSuffix ".timer") (builtins.filter (lib.hasSuffix ".timer") cfg.units)) (_: {
      after = ["app-lock-check.service"];
      unitConfig.ConditionPathExists = ["!${dir}/away"];
    });
  };
}
