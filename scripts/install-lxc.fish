#!/usr/bin/env fish
# fish front end for scripts/install-lxc.sh: unlocks the nixos Vaultwarden account with
# the bwunlock_nixos function when it is locked, then runs the bash script.
#
#   scripts/install-lxc.fish [--tmp] [--start] <template> <vmid>
#
#   --tmp     put the CT on the temporary migration address ($IP_MIGRATE_TMP in
#             site-vars.sh) instead of the template's own (same as IP=...)
#   --start   start the CT at the end (same as START=1)
#
# Every other setting is an environment variable, as for install-lxc.sh, e.g.
#   CORES=4 MEMORY=2048 DISK=32 scripts/install-lxc.fish --tmp --start mysql 820

argparse --name=install-lxc.fish h/help tmp start -- $argv; or exit 2
if set -q _flag_help; or test (count $argv) -ne 2
    sed -n '2,12s/^# \{0,1\}//p' (status filename)
    set -q _flag_help; and exit 0; or exit 2
end

set -l root (path resolve (path dirname (status filename))/..)
set -l bw_dir (set -q NIXOS_BW_DIR; and echo $NIXOS_BW_DIR; or echo $HOME/.config/bw-nixos)
set -l session_file (set -q XDG_RUNTIME_DIR; and echo $XDG_RUNTIME_DIR; or echo /run/user/(id -u))/bw-session-nixos

function __nixos_vault_unlocked --argument-names bw_dir session_file
    test -r $session_file; or return 1
    set -l st (env BITWARDENCLI_APPDATA_DIR=$bw_dir BW_SESSION=(cat $session_file) \
        bw status 2>/dev/null | jq -r .status 2>/dev/null)
    test "$st" = unlocked
end

if not __nixos_vault_unlocked $bw_dir $session_file
    if not functions -q bwunlock_nixos
        echo "error: the nixos vault is locked and bwunlock_nixos is not defined" >&2
        exit 1
    end
    echo "unlocking the nixos Vaultwarden account (bwunlock_nixos)" >&2
    bwunlock_nixos; or exit 1
    __nixos_vault_unlocked $bw_dir $session_file; or begin
        echo "error: still locked after bwunlock_nixos" >&2
        exit 1
    end
end

# The bash scripts read the session from this variable; a stale one from elsewhere
# must not win over the fresh file.
set -gx NIXOS_BW_SESSION (cat $session_file)

if set -q _flag_tmp
    set -l site_vars (set -q SITE_VARS; and echo $SITE_VARS; or echo $HOME/projects/nixos-site/site-vars.sh)
    set -gx IP (bash -c 'source "$1" && echo "$IP_MIGRATE_TMP"' _ $site_vars)
    test -n "$IP"; or begin
        echo "error: no IP_MIGRATE_TMP in $site_vars" >&2
        exit 1
    end
end
set -q _flag_start; and set -gx START 1

exec bash $root/scripts/install-lxc.sh $argv
