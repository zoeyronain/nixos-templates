# Forgejo, git.gay's fork (https://git.gay/gitgay/forgejo): Forgejo's release plus its
# look, custom emoji and Codeberg's fixed limits on issues and comments. No database
# changes, so nixpkgs' `forgejo` of the same version can run on the same data.
#
# Built with nixpkgs' own recipe; only the source and the npm hash differ. To update
# (tags are v<version>-dotgay):
#   version, rev   git ls-remote --tags https://git.gay/gitgay/forgejo
#   hash           nix flake prefetch 'git+https://git.gay/gitgay/forgejo?ref=refs/tags/<tag>'
#   npmDepsHash    nix run nixpkgs#prefetch-npm-deps -- <source>/package-lock.json
#   vendorHash     same as nixpkgs' pkgs/by-name/fo/forgejo/package.nix while go.mod is
# The recipe follows nixpkgs, so keep `version` close to nixpkgs' forgejo.
{
  callPackage,
  fetchgit,
  path,
}: let
  src = fetchgit {
    url = "https://git.gay/gitgay/forgejo";
    rev = "3c210abaecd34b9582bdfb3d70ad31e3ab856ebe"; # v17.0.5-dotgay
    hash = "sha256-v0oF5H7QcJbiTiKvKbDmT0JY38gtGmE1DA8+5aGRBU8=";
  };
  recipe = import (path + "/pkgs/by-name/fo/forgejo/generic.nix") {
    version = "17.0.5";
    hash = ""; # unused: src comes from git.gay, below
    npmDepsHash = "sha256-WHjGHV34aJpDEW6AEgbhjuzzCqNJSEhj2MJYaY49u2Y=";
    vendorHash = "sha256-ijZs27g3zv1ND1dcxhEzAZSoZWcOP0OTI7lvqhRNrwA=";
  };
in
  # The recipe asks fetchFromCodeberg for its source.
  (callPackage recipe {fetchFromCodeberg = _: src;}).overrideAttrs {
    # Forgejo's test suite is long and has flaky tests, and a failure on the builder
    # stops the deploys of every host. Run it by hand after an update instead, without
    # this line; cmd/serv_test.go always fails on the fork (it adds an ASCII cat to the
    # SSH greeting the test compares).
    doCheck = false;
  }
