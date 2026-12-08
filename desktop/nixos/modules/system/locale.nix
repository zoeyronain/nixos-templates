{config, ...}: {
  flake.modules.nixos.base = {
    time.timeZone = config.my.timeZone;
    i18n.defaultLocale = "en_US.UTF-8";
  };
}
