# The shared PostgreSQL server (../../../postgres/nixos) seen from this host: settings, a way to
# reach it, and the command that moves the databases of Fluxer and PluralKit there.
#
#   secrets/postgres-home.env    addresses with passwords: FLUXER_POSTGRES_URL, PLURALKIT_URI,
#                                PLURALKIT_DOTNET (made by postgres/nixos/scripts/app-passwords.sh)
#   files/postgres-ca.crt        the server's own authority, public. A new server makes a new
#                                one: copy /var/lib/postgresql/tls/ca.crt from there.
#   pg-home <app> <command>      a PostgreSQL client connected to the app's database:
#                                `sudo pg-home fluxer psql`
#   postgres-move                see ../scripts/postgres-move.sh
{
  config,
  lib,
  pkgs,
  ...
}: let
  postgresql = pkgs.postgresql_18;
  # needs <app> <table> <rows>: waits for the server, then fails unless the table has that many.
  needs = pkgs.writeShellApplication {
    name = "postgres-home-needs";
    runtimeInputs = [pgHome pkgs.coreutils];
    text = ''
      # After a power cut the server can come up later than this host.
      for _ in $(seq 180); do
        if pg-home "$1" pg_isready -q; then break; fi
        sleep 5
      done
      rows=$(pg-home "$1" psql -XAtc "select count(*) from (select from $2 limit $3) t")
      [ "$rows" -ge "$3" ] || { echo "$1: $2 on the shared server has only $rows rows, not starting" >&2; exit 1; }
    '';
  };
  pgHome = pkgs.writeShellApplication {
    name = "pg-home";
    runtimeInputs = [pkgs.gnused postgresql];
    runtimeEnv.POSTGRES_CA = config.apps.postgresHome.ca;
    text = builtins.readFile ../scripts/pg-home.sh;
  };
in {
  options.apps.postgresHome = {
    ca = lib.mkOption {
      type = lib.types.path;
      default = ../files/postgres-ca.crt;
      readOnly = true;
    };
    needs = lib.mkOption {
      type = lib.types.str;
      default = lib.getExe needs;
      readOnly = true;
      description = "Start guard: needs <app> <table> <rows>.";
    };
    command = lib.mkOption {
      type = lib.types.str;
      default = lib.getExe pgHome;
      readOnly = true;
      description = "pg-home, for units.";
    };
  };

  config = {
    apps.secrets = {
      "postgres-home.env" = {};
      # Only for the way back (`postgres-move back`) to the old container fluxer-db.
      "fluxer-db.env" = {};
    };

    environment.systemPackages = [
      pgHome
      (pkgs.writeShellApplication {
        name = "postgres-move";
        runtimeInputs = with pkgs; [pgHome coreutils gnused curl diffutils gawk gnugrep util-linux];
        text = builtins.readFile ../scripts/postgres-move.sh;
      })
    ];
  };
}
