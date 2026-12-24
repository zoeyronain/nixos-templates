## NixOS Validation & QEMU VM Testing (on the desktop)
- **Fast build check** (verifies full system closure compiles without booting):
  `nix build .#nixosConfigurations.<host>.config.system.build.toplevel --no-link`
- **Evaluation-only check** (evaluate the dev shell first: devenv downloads sources during evaluation, which `--no-build` can't do, so the check fails with `path '…-source.drv' is not valid` when they aren't in the store yet):
  `nix eval --no-eval-cache --raw .#devShells.x86_64-linux.default.drvPath && nix flake check --no-build`
- **Full QEMU boot & integration test** (boots VM in sandbox and runs `testScript`):
  `nix build .#checks.x86_64-linux.vm-test -L`
- **Interactive debugging** (only if a test fails and needs manual inspection):
  `nix build .#checks.x86_64-linux.vm-test.driver && ./result/bin/nixos-test-driver --interactive`

