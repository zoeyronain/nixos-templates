#!/usr/bin/env bash
# Write secrets/backup.env for the off-site backup: see scripts/backup-secret.sh.
exec "$(dirname "$0")/../../../scripts/backup-secret.sh" vaultwarden
