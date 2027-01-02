# pg-home <fluxer|pluralkit> <command...>: runs a PostgreSQL client connected to the app's
# database on the shared server (../../../postgres/nixos). The settings come from
# /run/secrets/postgres-home.env (root and apps can read it); the password is only in the
# client's environment, never in a command line.
set -euo pipefail
app=${1:?usage: pg-home fluxer|pluralkit command...}
shift
case $app in
  fluxer) key=FLUXER_POSTGRES_URL ;;
  pluralkit) key=PLURALKIT_URI ;;
  *) echo "pg-home: unknown app $app" >&2; exit 2 ;;
esac
# <scheme>://<user>:<password>@<host>:<port>/<database>
url=$(sed -n "s/^$key=//p" "${POSTGRES_HOME_ENV:-/run/secrets/postgres-home.env}")
[ -n "$url" ] || { echo "pg-home: no $key" >&2; exit 2; }
rest=${url#*://}
export PGUSER=${rest%%:*}
rest=${rest#*:}
export PGPASSWORD=${rest%%@*}
rest=${rest#*@}
export PGHOST=${rest%%:*}
rest=${rest#*:}
export PGPORT=${rest%%/*} PGDATABASE=${rest#*/}
export PGSSLMODE=verify-ca PGSSLROOTCERT=${POSTGRES_CA:?} PGCONNECT_TIMEOUT=10
exec "$@"
