# Gearshift (https://github.com/dmahringer/gearshift): Logitech G device control
# (DPI, lighting, buttons, macros, per-game profiles). Not in nixpkgs, so it is built
# here from a pinned commit of the zoeyronain fork (upstream plus `gearshiftd
# --no-lighting` so OpenRGB can keep the LEDs, and `--evdev-proxy` so it works
# behind the G903 debounce filter). Its install.sh (a pip venv in the
# home folder) is not used.
{
  lib,
  python3Packages,
  fetchFromGitHub,
  qt6,
}:
python3Packages.buildPythonApplication {
  pname = "gearshift";
  version = "0.8.2";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "zoeyronain";
    repo = "Gearshift";
    rev = "ed93a54c50b2d26eec77ffd457a0d1e1ef6fedee";
    hash = "sha256-eSXGB2zaIQAQMIocUk4lK2ILLXeQ0WW3Dc+o2yo7aJg=";
  };

  build-system = [python3Packages.setuptools];
  dependencies = with python3Packages; [
    pyside6
    jeepney
  ];

  # nixpkgs' pyside6 is the whole of PySide6, with no separate "essentials" package.
  pythonRemoveDeps = ["PySide6-Essentials"];

  nativeBuildInputs = [qt6.wrapQtAppsHook];
  buildInputs = [qt6.qtwayland];
  dontWrapQtApps = true;
  preFixup = ''
    makeWrapperArgs+=("''${qtWrapperArgs[@]}")
  '';

  postInstall = ''
    install -Dm644 data/70-gearshift.rules $out/lib/udev/rules.d/70-gearshift.rules
    install -Dm644 gearshift/gui/gearshift.svg $out/share/icons/hicolor/scalable/apps/gearshift.svg
    install -Dm644 data/gearshift.desktop $out/share/applications/gearshift.desktop
  '';

  # Its tests talk to devices and Qt; the package is checked by importing it.
  doCheck = false;
  pythonImportsCheck = ["gearshift"];

  meta = {
    description = "Logitech G device control for Linux";
    homepage = "https://github.com/dmahringer/gearshift";
    license = lib.licenses.gpl3Plus;
    mainProgram = "gearshift";
    platforms = lib.platforms.linux;
  };
}
