# Android Studio, plus `adb`, `fastboot` and Flutter on PATH. Studio downloads the SDK, emulator and
# build tools itself (first start: the setup wizard) into ~/Android/Sdk; Gradle builds from
# a terminal find them through ANDROID_HOME and run them through nix-ld (sunbird.nix).
# Phones need no udev rule or group: systemd gives the logged-in user access.
{
  flake.modules.homeManager.dev = {
    config,
    pkgs,
    ...
  }: {
    home.packages = with pkgs; [
      android-studio
      android-tools
      flutter
    ];
    home.sessionVariables.ANDROID_HOME = "${config.home.homeDirectory}/Android/Sdk";
  };
}
