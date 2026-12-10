#!/usr/bin/env bash
# Print a one-time password reset link for the BookOrbit admin account, valid for
# 1 hour. Run on the admin machine, in your own terminal: the link is a credential.
set -euo pipefail

PVE="${PVE:-pve}"
CT=824
# shellcheck source=/dev/null
. "${SITE_VARS:-$HOME/projects/nixos-site/site-vars.sh}"

token=$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')
hash=$(printf %s "$token" | sha256sum | cut -d' ' -f1)
# shellcheck disable=SC2029,SC2087 # $CT and $hash are meant to expand here
user=$(ssh "$PVE" "pct exec $CT -- /run/current-system/sw/bin/bash -lc 'cd /tmp && runuser -u postgres -- psql -d bookorbit -qAt -v ON_ERROR_STOP=1'" <<SQL
insert into password_reset_tokens (user_id, token_hash, expires_at)
select id, '$hash', now() + interval '1 hour' from users where is_superuser order by id limit 1;
select username from users where is_superuser order by id limit 1;
SQL
)
echo "Username: $user"
echo "Open:     https://read.$DOMAIN_LAB/reset-password?token=$token"
