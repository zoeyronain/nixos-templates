# The default browser since 2027-01-01. The profile was copied from Waterfox
# (apps/waterfox.nix, kept as the way back) and lives in ~/.config/mozilla/firefox.
{
  flake.modules.nixos.desktop = {
    programs.firefox.enable = true;
  };

  # Web links, html files and the browser handlers (xdg-open, xdg-settings). An existing
  # ~/.config/mimeapps.list is not changed by this (desktop/mimeapps.nix).
  flake.modules.homeManager.desktop = {
    xdg.mimeApps = {
      enable = true;
      defaultApplications = {
        "text/html" = "firefox.desktop";
        "x-scheme-handler/http" = "firefox.desktop";
        "x-scheme-handler/https" = "firefox.desktop";
        "x-scheme-handler/about" = "firefox.desktop";
        "x-scheme-handler/unknown" = "firefox.desktop";
      };
    };
  };
}
