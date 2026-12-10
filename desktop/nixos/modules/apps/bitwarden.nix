# Bitwarden CLI unlocked for the whole login session, as on CachyOS.
#
# Two CLI accounts on Vaultwarden, each with its own data dir:
#   master  ~/.config/Bitwarden CLI (bw's default)  -> `bw`
#   nixos   ~/.config/bw-nixos                       -> `bw-nixos`
# Their master passwords live in gnome-keyring (unlocked by greetd at login, see
# desktop/greetd.nix), stored once by hand:
#   secret-tool store --label="Bitwarden master" service bitwarden username master
#   secret-tool store --label="Bitwarden nixos"  service bitwarden username nixos
#
# `bwunlock [master|nixos]` (both when no argument) unlocks with that password and
# writes the session key to $XDG_RUNTIME_DIR/bw-session(-nixos): RAM only, mode 600,
# gone at logout or reboot. Unlike CachyOS (fish universal variables) the key is never
# written to disk. `bwlock` locks the vault and removes the file. Noctalia runs them:
# unlock once it has started and when the screen unlocks, lock when the screen locks.
#
# The zsh `bw` / `bw-nixos` functions read the current key from that file on every
# call, so a shell opened before an unlock still works. `bw-session-exec <cmd>` runs a
# command with BW_SESSION set from it, for scripts and tools outside zsh.
{
  flake.modules.homeManager.desktop = {
    lib,
    pkgs,
    ...
  }: let
    bwunlock = pkgs.writeShellApplication {
      name = "bwunlock";
      runtimeInputs = [pkgs.bitwarden-cli pkgs.libsecret pkgs.libnotify pkgs.coreutils];
      text = ''
        run="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
        export DBUS_SESSION_BUS_ADDRESS="''${DBUS_SESSION_BUS_ADDRESS:-unix:path=$run/bus}"

        unlock() { # <account> <session file> [data dir]
          local account="$1" file="$run/$2" err session
          if [ -n "''${3:-}" ]; then export BITWARDENCLI_APPDATA_DIR="$3"; else unset BITWARDENCLI_APPDATA_DIR; fi

          BW_PASSWORD="$(secret-tool lookup service bitwarden username "$account" 2>/dev/null || true)"
          if [ -z "$BW_PASSWORD" ]; then
            notify-send -u critical -a "Bitwarden CLI ($account)" "Auto-unlock failed" \
              "No master password in the keyring (secret-tool store ... username $account)."
            return 1
          fi
          export BW_PASSWORD
          err="$(mktemp)"
          if session="$(bw unlock --passwordenv BW_PASSWORD --raw 2>"$err")" && [ -n "$session" ]; then
            (umask 077; printf '%s' "$session" >"$file")
            rm -f "$err"
            notify-send -a "Bitwarden CLI ($account)" "Vault unlocked" "Session key in $file"
          else
            notify-send -u critical -a "Bitwarden CLI ($account)" "Auto-unlock failed" "$(cat "$err")"
            rm -f "$err"
            return 1
          fi
          unset BW_PASSWORD
        }

        rc=0
        case "''${1:-all}" in
          master) unlock master bw-session || rc=1 ;;
          nixos) unlock nixos bw-session-nixos "$HOME/.config/bw-nixos" || rc=1 ;;
          all)
            unlock master bw-session || rc=1
            unlock nixos bw-session-nixos "$HOME/.config/bw-nixos" || rc=1
            ;;
          *) echo "usage: bwunlock [master|nixos]" >&2; exit 2 ;;
        esac
        exit "$rc"
      '';
    };

    bwlock = pkgs.writeShellApplication {
      name = "bwlock";
      runtimeInputs = [pkgs.bitwarden-cli pkgs.coreutils];
      text = ''
        run="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

        lock() { # <session file> [data dir]
          local file="$run/$1"
          if [ -n "''${2:-}" ]; then export BITWARDENCLI_APPDATA_DIR="$2"; else unset BITWARDENCLI_APPDATA_DIR; fi
          if [ -r "$file" ]; then
            BW_SESSION="$(cat "$file")" bw lock >/dev/null 2>&1 || true
          fi
          rm -f "$file"
        }

        case "''${1:-all}" in
          master) lock bw-session ;;
          nixos) lock bw-session-nixos "$HOME/.config/bw-nixos" ;;
          all)
            lock bw-session
            lock bw-session-nixos "$HOME/.config/bw-nixos"
            ;;
          *) echo "usage: bwlock [master|nixos]" >&2; exit 2 ;;
        esac
      '';
    };

    bwSessionExec = pkgs.writeShellApplication {
      name = "bw-session-exec";
      text = ''
        file="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bw-session"
        if [ -r "$file" ]; then
          BW_SESSION="$(<"$file")"
          export BW_SESSION
        fi
        exec "$@"
      '';
    };
  in {
    # libsecret: `secret-tool`, to store the master passwords in the keyring once.
    home.packages = [bwunlock bwlock bwSessionExec pkgs.libsecret];

    # Noctalia merges every *.toml in ~/.config/noctalia/; the main config.toml (from
    # the site repo) has no [hooks] table of its own.
    xdg.configFile."noctalia/bitwarden.toml".text = ''
      [hooks]
      started = "${lib.getExe bwunlock}"
      session_locked = "${lib.getExe bwlock}"
      session_unlocked = "${lib.getExe bwunlock}"
    '';

    programs.zsh.initContent = ''
      bw() {
        local f="''${XDG_RUNTIME_DIR:-/run/user/$UID}/bw-session"
        if [[ -r $f ]]; then BW_SESSION="$(<$f)" command bw "$@"; else command bw "$@"; fi
      }
      bw-nixos() {
        local f="''${XDG_RUNTIME_DIR:-/run/user/$UID}/bw-session-nixos"
        if [[ -r $f ]]; then
          BITWARDENCLI_APPDATA_DIR="$HOME/.config/bw-nixos" BW_SESSION="$(<$f)" command bw "$@"
        else
          BITWARDENCLI_APPDATA_DIR="$HOME/.config/bw-nixos" command bw "$@"
        fi
      }
    '';
  };
}
