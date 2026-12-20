## NixOS Validation & QEMU VM Testing (on the desktop)
- **Fast build check** (verifies full system closure compiles without booting):
  `nix build .#nixosConfigurations.<host>.config.system.build.toplevel --no-link`
- **Full QEMU boot & integration test** (boots VM in sandbox and runs `testScript`):
  `nix build .#checks.x86_64-linux.vm-test -L`
- **Interactive debugging** (only if a test fails and needs manual inspection):
  `nix build .#checks.x86_64-linux.vm-test.driver && ./result/bin/nixos-test-driver --interactive`

