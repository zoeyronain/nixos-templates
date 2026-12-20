# builder

Always-on NixOS Proxmox LXC that builds every host into the LAN cache and opens the weekly
update PR (replaces the desktop's `cache-build` and `flake-update` timers). Details are
written once the container is running; see `modules/builder.nix` for what it does.
