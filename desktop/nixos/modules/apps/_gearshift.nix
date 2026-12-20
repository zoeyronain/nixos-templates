# Gearshift (https://github.com/dmahringer/gearshift): Logitech G device control
# (DPI, lighting, buttons, macros, per-game profiles). Not in nixpkgs, so it is built
# here from a pinned commit; its install.sh (a pip venv in the home folder) is not used.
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
    owner = "dmahringer";
    repo = "gearshift";
    rev = "004d5b494e02cf7b89528b1a34d9357f9b7341fe";
    hash = "sha256-l1q3vqVFibqVGm3mcFIlB0Zia1Kgr9J60BwaFxodbFg=";
  };

  # Adds `gearshiftd --no-lighting`, which never touches the LEDs so OpenRGB can keep
  # them. Not upstream yet; drop it once Gearshift has a switch of its own.
  patches = [./_gearshift-no-lighting.patch];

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
