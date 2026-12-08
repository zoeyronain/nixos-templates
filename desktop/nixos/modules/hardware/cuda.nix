# CUDA toolkit + the NixOS CUDA binary cache (cache.nixos.org has no unfree CUDA).
{
  flake.modules.nixos.nvidia = {pkgs, ...}: {
    environment.systemPackages = [pkgs.cudaPackages.cudatoolkit];

    nix.settings = {
      extra-substituters = ["https://cache.nixos-cuda.org"];
      extra-trusted-public-keys = [
        "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
      ];
    };

    # Build CUDA into everything that supports it (Blender, OpenCV, PyTorch…).
    # Off by default: many long local builds the cache may not cover.
    # nixpkgs.config.cudaSupport = true;
  };
}
