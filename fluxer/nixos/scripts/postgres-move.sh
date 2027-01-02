# Moves the databases of Fluxer and PluralKit from their containers on this host to the
# shared PostgreSQL server (../../../postgres/nixos). On the host, as root:
#
#   postgres-move check   connection, and what is in the two new databases
#   postgres-move trial   copy and compare while the apps keep running, then empty the new
#                         databases again. What is loaded there also reaches the standby.
#   postgres-move move    stop the apps, copy, compare, start them on the new server. Goes
#                         back by itself when something is wrong before the end.
#   postgres-move back    the old databases again, as they were at the move. LOSES everything
#                         written since.
#
# Nothing is ever written to the old databases. Connection settings come from
# /run/secrets/postgres-home.env; nothing secret is shown or put in a command line.
set -euo pipefail
cd /
export PATH="$PATH:/run/wrappers/bin:/run/current-system/sw/bin"

state=${STATE_DIR:-/var/lib/postgres-move}
apps=(fluxer pluralkit)

say() { echo "$(date +%T) $*"; }
die() { echo "$*" >&2; exit 1; }
units() { systemctl --user -M apps@ "$@"; }

# The old servers: container, account and database.
old_db() {
  case $1 in
    fluxer) echo fluxer-db fluxer fluxer ;;
    pluralkit) echo pluralkit-db-1 postgres postgres ;;
  esac
}

# new <app> <command...>: the command, connected to the app's new database.
new() { pg-home "$@"; }

# One line per table (rows and a checksum over all of them), sequence, index, constraint,
# function, trigger and view. Equal output = equal databases. NOT NULL is left out: only
# PostgreSQL 18 lists it as a constraint.
fingerprint_sql=$(cat <<'SQL'
set timezone = 'UTC';
set search_path = pg_catalog, public;
select format('select %L, count(*), coalesce(sum(hashtextextended(t::text, 0)::numeric), 0) from %I.%I t',
              'table ' || relname, nspname, relname)
  from pg_class c join pg_namespace n on n.oid = relnamespace
  where nspname = 'public' and relkind in ('r', 'm') and not exists (select from pg_depend d where d.classid = 'pg_class'::regclass and d.objid = c.oid and d.deptype = 'e') \gexec
select 'sequence ' || sequencename, last_value from pg_sequences where schemaname = 'public';
select 'index ' || indexname, md5(indexdef) from pg_indexes where schemaname = 'public';
select 'constraint ' || conrelid::regclass || ' ' || conname, md5(pg_get_constraintdef(oid))
  from pg_constraint where connamespace = 'public'::regnamespace and contype <> 'n';
select 'function ' || proname || ' ' || md5(pg_get_function_arguments(oid)), md5(prosrc)
  from pg_proc where pronamespace = 'public'::regnamespace and not exists (select from pg_depend d where d.classid = 'pg_proc'::regclass and d.objid = oid and d.deptype = 'e');
select 'trigger ' || tgname, md5(pg_get_triggerdef(oid)) from pg_trigger where not tgisinternal;
select 'view ' || relname from pg_class
  where relnamespace = 'public'::regnamespace and relkind = 'v' and not exists (select from pg_depend d where d.classid = 'pg_class'::regclass and d.objid = oid and d.deptype = 'e');
SQL
)

tables_sql="select count(*) from pg_tables where schemaname = 'public'"
empty_sql='drop owned by current_user cascade'

# need_empty <app>: fails, with the reason, unless the new database can be reached and is empty.
need_empty() {
  local n
  n=$(new "$1" psql -XAtc "$tables_sql" </dev/null) || { echo "$1: no connection to the new database" >&2; return 1; }
  [ "$n" = 0 ] || { echo "$1: the new database is not empty ($n tables)" >&2; return 1; }
}

# copy <app>: dump, load and compare. The dump and the old side's fingerprint read the same
# moment, so this also works while the app runs. Counters (sequences) ignore that moment, so a
# trial leaves them out.
copy() {
  local app=$1 container user db snapshot start=$SECONDS
  read -r container user db < <(old_db "$app")
  need_empty "$app" || return 1

  coproc HOLD { appsdocker exec -i "$container" psql -XAtq -U "$user" -d "$db"; }
  local hold_pid=$! in=${HOLD[1]} out=${HOLD[0]}
  echo 'begin isolation level repeatable read; select pg_export_snapshot();' >&"$in"
  read -r -t 20 snapshot <&"$out" || { echo "$app: no snapshot of the old database" >&2; return 1; }

  appsdocker exec "$container" pg_dump -U "$user" -d "$db" -Fc -Z1 --no-owner --no-acl \
    --snapshot="$snapshot" </dev/null >"$tmp/$app.dump" || return 1
  say "$app: dumped, $(stat -c %s "$tmp/$app.dump") bytes ($((SECONDS - start)) s)"

  new "$app" pg_restore --no-owner --no-acl --no-comments --exit-on-error --single-transaction \
    -d "$app" "$tmp/$app.dump" </dev/null || return 1
  new "$app" psql -XAtqc 'analyze' </dev/null 2>/dev/null || return 1
  say "$app: loaded ($((SECONDS - start)) s)"

  printf "begin isolation level repeatable read;\nset transaction snapshot '%s';\n%s\n" "$snapshot" "$fingerprint_sql" |
    appsdocker exec -i "$container" psql -XAtq -v ON_ERROR_STOP=1 -U "$user" -d "$db" | LC_ALL=C sort >"$tmp/$app.old" || return 1
  new "$app" psql -XAtq -v ON_ERROR_STOP=1 <<<"$fingerprint_sql" | LC_ALL=C sort >"$tmp/$app.new" || return 1
  echo 'commit; \q' >&"$in"
  wait "$hold_pid" 2>/dev/null || true

  if [ -n "$trying" ]; then sed -i "/^sequence /d" "$tmp/$app.old" "$tmp/$app.new"; fi
  grep -q '^table ' "$tmp/$app.old" || { echo "$app: nothing to compare" >&2; return 1; }
  if ! diff "$tmp/$app.old" "$tmp/$app.new"; then
    echo "$app: the copy differs" >&2
    return 1
  fi
  say "$app: identical, $(grep -c '^table ' "$tmp/$app.old") tables with $(awk -F'|' '/^table /{n+=$2} END{print n+0}' "$tmp/$app.old") rows, $(wc -l <"$tmp/$app.old") lines compared ($((SECONDS - start)) s)"
}

empty() {
  local app=$1
  new "$app" psql -XAtqc "$empty_sql" </dev/null 2>/dev/null
  [ "$(new "$app" psql -XAtc "$tables_sql" </dev/null)" = 0 ] || die "$app: the new database is NOT empty"
  say "$app: new database emptied"
}

code() { curl -s -m 5 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$1" || true; }

# The id of one system: the API has to find it in the database.
pluralkit_system() {
  local sql="select hid from systems limit 1"
  if [ "$1" = old ]; then
    appsdocker exec pluralkit-db-1 psql -U postgres -XAtc "$sql" </dev/null
  else
    new pluralkit psql -XAtc "$sql" </dev/null
  fi
}

# Both apps answer, and (after the move) hold connections to the new server.
answers() {
  local where=$1 hid
  for _ in $(seq 90); do
    hid=$(pluralkit_system "$where" 2>/dev/null) || hid=none
    if [ "$(code 8080/)" = 200 ] && [ "$(code 8080/health)" = 200 ] && [ "$(code "5000/v2/systems/$hid")" = 200 ] && [ "$(code 8090/)" = 200 ] &&
      [ "$(appsdocker inspect -f '{{.State.Running}}' pluralkit-bot-1 2>/dev/null)" = true ] && { [ "$where" = old ] || connected; }; then
      say "Fluxer, PluralKit's API and its dashboard answer"
      return 0
    fi
    sleep 1
  done
  echo "Fluxer $(code 8080/), PluralKit's API $(code "5000/v2/systems/$hid"), dashboard $(code 8090/)" >&2
  return 1
}
connected() {
  local app n
  for app in "${apps[@]}"; do
    n=$(new "$app" psql -XAtc "select count(*) from pg_stat_activity where usename = current_user and pid <> pg_backend_pid()" </dev/null) || return 1
    [ "$n" -gt 0 ] || return 1
  done
}

stop_apps() {
  say "stopping Fluxer and PluralKit"
  appsdocker stop -t 130 fluxer-fluxer-1 pluralkit-bot-1 pluralkit-api-1 pluralkit-dotnet-api-1 pluralkit-dashboard-1 >/dev/null
}

# The compose files the containers were started with before the move.
save_old() {
  local c=$1 project=$2
  appsdocker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}|{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$c" >"$state/$project"
  [ -s "$state/$project" ]
  # Keep a generated compose file from being garbage-collected.
  local file
  IFS='|' read -r file _ <"$state/$project"
  case $file in /nix/store/*) nix-store --realise "$file" --add-root "$state/keep-$project" >/dev/null ;; esac
}
start_old() {
  local project file dir
  appsdocker start fluxer-db pluralkit-db-1 >/dev/null
  for project in pluralkit fluxer; do
    IFS='|' read -r file dir <"$state/$project"
    appsdocker compose --project-name "$project" --project-directory "$dir" --file "$file" up --detach 2>&1 | tail -n 3
  done
}

go_back() {
  moving=''
  set +e
  trap "" INT TERM HUP
  echo "something is wrong: back to the old databases" >&2
  stop_apps
  start_old
  if answers old; then
    echo "the old databases are in use again; revert the switch in the repository too" >&2
  else
    echo "CHECK BY HAND: the apps do not answer on the old databases" >&2
  fi
  for app in "${apps[@]}"; do empty "$app"; done
}

move() {
  local app began
  for app in "${apps[@]}"; do
    grep -q postgres-home-needs "/etc/systemd/user/compose-$app.service" || die "compose-$app does not use the new server yet: deploy the switch first"
  done
  [ ! -e "$state/moved" ] || die "already moved ($state/moved)"
  for app in "${apps[@]}"; do
    need_empty "$app" || exit 1
  done
  save_old fluxer-fluxer-1 fluxer
  save_old pluralkit-bot-1 pluralkit

  began=$SECONDS
  moving=1 # from here on, every exit goes back
  stop_apps
  copy fluxer || exit 1
  copy pluralkit || exit 1
  say "starting on the new server"
  units restart compose-fluxer compose-pluralkit
  answers new || exit 1
  moving=''
  touch "$state/moved"
  say "moved, offline for at most $((SECONDS - began)) s"
  appsdocker stop -t 120 fluxer-db pluralkit-db-1 >/dev/null
  say "the old databases are stopped and kept (way back: postgres-move back)"
}

[ "$(id -u)" = 0 ] || die "run it as root"
umask 077
mkdir -p "$state"
exec 9>"$state/lock"
flock -n 9 || die "it is already running"
# Dumps hold everything the apps know: only in memory, and gone at the end.
tmp=$(mktemp -d -p /run postgres-move.XXXXXX)
moving=''
trying=''
cleanup() {
  rm -rf "$tmp"
  if [ -n "$moving" ]; then go_back; fi
  if [ -n "$trying" ]; then
    for app in "${apps[@]}"; do empty "$app"; done
  fi
}
trap cleanup EXIT

case ${1:-} in
  check)
    for app in "${apps[@]}"; do
      line=$(new "$app" psql -XAtc "select 'PostgreSQL ' || current_setting('server_version') || ', encrypted: ' || (select ssl from pg_stat_ssl where pid = pg_backend_pid()) || ', size ' || pg_size_pretty(pg_database_size(current_database()))" </dev/null) || die "$app: no connection"
      say "$app: $line, $(new "$app" psql -XAtc "$tables_sql" </dev/null) tables"
    done
    ;;
  trial)
    for app in "${apps[@]}"; do
      need_empty "$app" || exit 1
    done
    result=0 trying=1 # from here on, every exit empties them again
    for app in "${apps[@]}"; do
      copy "$app" || result=1
      empty "$app"
    done
    trying=''
    [ $result = 0 ] || die "the trial failed"
    ;;
  move) move ;;
  back)
    [ -e "$state/moved" ] || die "nothing to go back to"
    read -r -p "Everything written since the move is lost. Type 'back': " answer
    [ "$answer" = back ] || die "nothing done"
    stop_apps
    start_old
    answers old
    rm "$state/moved"
    say "the old databases are in use. The new ones still hold their data. Revert the switch in the repository."
    ;;
  *) die "usage: postgres-move check|trial|move|back" ;;
esac
