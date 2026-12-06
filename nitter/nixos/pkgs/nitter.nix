# Nitter at the commit CT 109 was running (2026.09.07-376f149), built from source.
# nixpkgs 26.11 has an older snapshot (2026-07-11) marked broken because it needs
# PCRE v1, which nixpkgs removed; ./pcre.nix supplies it.
#
# Updating: change rev + hash (`nix flake prefetch github:zedeus/nitter/<rev>`), and
# if nitter.nimble's `requires` changed, regenerate the lock (nim_lk) next to this file.
{
  nitter,
  callPackage,
  fetchFromGitHub,
}: let
  pcre = callPackage ./pcre.nix {};
in
  nitter.overrideAttrs (prev: {
    version = "2026.09.07"; # the about page appends the rev itself

    src = fetchFromGitHub {
      owner = "zedeus";
      repo = "nitter";
      rev = "376f14908e27e095049bbbeb648e742501144010";
      hash = "sha256-zsfbQDvQjgRqhREJvIHwhSx4u5CnTmamKjpkGTbz9E4=";
    };

    buildInputs = (prev.buildInputs or []) ++ [pcre];
    # nixpkgs Nim refuses std/pcre unless told pcre v1 is provided.
    nimFlags = (prev.nimFlags or []) ++ ["-d:usePcre"];

    passthru = (prev.passthru or {}) // {inherit pcre;};
    meta = prev.meta // {broken = false;};
  })
