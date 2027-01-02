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
    command = lib.mkOption {
      type = lib.types.str;
      default = lib.getExe pgHome;
      readOnly = true;
      description = "pg-home, for units.";
    };
  };

  config = {
    apps.secrets."postgres-home.env" = {};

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
