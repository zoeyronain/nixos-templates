# Values shared across files. Any module reads them as `config.my.*` instead
# of threading them through specialArgs.
{lib, ...}: {
  options.my = {
    username = lib.mkOption {
      type = lib.types.str;
      description = "Primary user account on every host.";
    };
    timeZone = lib.mkOption {
      type = lib.types.str;
      description = "Default time zone.";
    };
  };

  config.my = {
    username = "zastra";
    timeZone = "America/Chicago";
  };
}
