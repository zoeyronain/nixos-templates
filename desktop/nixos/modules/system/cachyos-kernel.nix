# CachyOS kernel from xddxdd/nix-cachyos-kernel (Chaotic-Nyx's successor).
{inputs, ...}: {
  flake.modules.nixos.base = {pkgs, ...}: {
    # `pinned` uses the flake's own nixpkgs revision so the kernel is a cache hit.
    nixpkgs.overlays = [inputs.nix-cachyos-kernel.overlays.pinned];

    # Non-LTO build: out-of-tree modules (NVIDIA) compile with GCC as-is.
    # Others: linuxPackages-cachyos-lts, -bore, -latest-x86_64-v3, …
    boot.kernelPackages = pkgs.cachyosKernels.linuxPackages-cachyos-latest;

    nix.settings = {
      extra-substituters = ["https://cache.lantian.pub/lantian"];
      extra-trusted-public-keys = ["lantian:WVGO7vsRMSEN+h7Lp7kv6SAmrkEXgUGbbXm7jMDjBuQ="];
    };
  };
}
