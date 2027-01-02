{
  flake.modules.homeManager.dev = {
    config,
    lib,
    pkgs,
    ...
  }: let
    # Copilot's chat brings its own ripgrep. nixpkgs patches that static program like a normal
    # one, after which it crashes at every start and each search in the chat fails (seen with
    # 1.151.1). Use the packaged ripgrep, as nixpkgs does for VS Code's own search. Repacks the
    # download, compiles nothing. Drop it once the chat can search without it.
    vscode = pkgs.vscode.overrideAttrs (old: {
      preFixup =
        (old.preFixup or "")
        + ''
          rg="$out/lib/vscode/resources/app/node_modules.asar.unpacked/@microsoft/copilot-sdk-linux-x64/ripgrep/bin/linux-x64/rg"
          [ -f "$rg" ] || { echo "Copilot's ripgrep moved, see modules/dev/editors.nix" >&2; exit 1; }
          ln -sf ${pkgs.ripgrep}/bin/rg "$rg"
        '';
    });
  in {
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
        pkgs.runCommandLocal "${vscode.pname}-${vscode.version}" {
          inherit (vscode) pname version meta;
          # fhs/fhsWithPackages would run the unpatched wrapper.
          passthru = removeAttrs vscode.passthru ["fhs" "fhsWithPackages"];
        } ''
          mkdir -p "$out/bin"
          ln -s ${vscode}/share "$out/share"
          cp ${vscode}/bin/code "$out/bin/code"
          chmod +w "$out/bin/code"
          substituteInPlace "$out/bin/code" --replace-fail \
            ' ''${NIXOS_OZONE_WL:+''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true --wayland-text-input-version=3}}' ""
        '';
    };

    # Zed, with OpenCode in its agent panel. The command is `zeditor`.
    programs.zed-editor = {
      enable = true;
      extensions = ["nix"];
      extraPackages = [pkgs.nixd];
      # Changes made in Zed are kept, like in VS Code; these values come back at every rebuild.
      userSettings = {
        auto_update = false;
        telemetry = {
          diagnostics = false;
          metrics = false;
        };
        agent_servers.OpenCode = {
          type = "custom";
          command = lib.getExe config.programs.opencode.package;
          args = ["acp"];
        };
      };
    };
  };
}
