{
  flake.modules.homeManager.dev = {pkgs, ...}: {
    programs.vscode = {
      enable = true;
      # settings.json stays a normal file, so VS Code can save changes made in its settings.
      # Every rebuild puts the values declared here back (fonts and colours from Stylix).
      profiles.default.mutableUserSettings = true;
      # nixpkgs' `code` wrapper adds Chromium flags (--ozone-platform-hint, --enable-features,
      # --enable-wayland-ime, --wayland-text-input-version) when NIXOS_OZONE_WL is set. The
      # `code` CLI does not know them and prints a warning for each one. Electron 43 picks
      # Wayland by itself and there is no IME here, so the flags are cut out of a copy of
      # the wrapper script. NIXOS_OZONE_WL itself stays set, so apps started from VS Code's
      # terminal still get it. No rebuild of VS Code; --replace-fail breaks the build when
      # nixpkgs changes the line, so this does not go stale silently.
      package =
        pkgs.runCommandLocal "${pkgs.vscode.pname}-${pkgs.vscode.version}" {
          inherit (pkgs.vscode) pname version meta;
          # fhs/fhsWithPackages would run the unpatched wrapper.
          passthru = removeAttrs pkgs.vscode.passthru ["fhs" "fhsWithPackages"];
        } ''
          mkdir -p "$out/bin"
          ln -s ${pkgs.vscode}/share "$out/share"
          cp ${pkgs.vscode}/bin/code "$out/bin/code"
          chmod +w "$out/bin/code"
          substituteInPlace "$out/bin/code" --replace-fail \
            ' ''${NIXOS_OZONE_WL:+''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true --wayland-text-input-version=3}}' ""
        '';
    };
  };
}
