# Key server for the rented standby server: that one cannot open its encrypted disks by
# itself and asks for the key after every restart. One Docker container dials the WireGuard
# link to it (so no port is opened here) and answers on the link only. It runs from boot.
#
# Address, ports and the encrypted keys come from the private site repo (standby/, readable
# with this machine's own age key). Only one key server may be connected at a time: stop
# this one (`sudo systemctl stop docker-standby-unlock`) before using standby/unlock.sh
# on another PC.
{inputs, ...}: let
  dir = "${inputs.site}/standby";
  # `name = "value";` lines, shared with unlock.sh: TOML once the semicolons are gone.
  server = fromTOML (builtins.replaceStrings [";"] [""] (builtins.readFile "${dir}/server.conf"));
in {
  configurations.nixos.desktop.module = {
    config,
    lib,
    pkgs,
    ...
  }: let
    keys = ["server_link_key" "unlocker_link_key" "disk_key"];

    start = pkgs.writeShellScript "standby-unlock" ''
      set -eu
      umask 077
      export PATH=${lib.makeBinPath [pkgs.iproute2 pkgs.wireguard-tools pkgs.busybox]}
      base64 -d /keys/disk_key >/run/disk # /run is in memory
      ip link add wg0 type wireguard
      wg set wg0 private-key /keys/unlocker_link_key \
        peer "$(wg pubkey </keys/server_link_key)" endpoint ${server.ip}:${toString server.port} \
        allowed-ips ${server.node}/32 persistent-keepalive 15
      ip addr add ${server.unlocker}/24 dev wg0
      ip link set wg0 up
      # Real traffic: without it the link takes minutes to come back after the server restarted.
      while sleep 3; do ping -c1 -W1 ${server.node} >/dev/null 2>&1 || true; done &
      exec /kms-server -key-path /run/disk -kms-api-endpoint ${server.unlocker}:4050
    '';

    image = pkgs.dockerTools.buildLayeredImage {
      name = "standby-unlock";
      fromImage = pkgs.dockerTools.pullImage {
        imageName = "ghcr.io/siderolabs/kms-server";
        imageDigest = "sha256:422b06d85ebb84880847604a7888d6226bbd178d858e2e1fa0eec51a0c22caca";
        hash = "sha256-3IYplV6aTIlmI1jseJRl52fwBEJfeY6xux6PloTcLQc=";
        finalImageTag = "v0.1.0";
      };
      config.Entrypoint = ["${start}"];
    };
  in {
    boot.kernelModules = ["wireguard"];

    sops.secrets = lib.genAttrs' keys (key:
      lib.nameValuePair "standby/${key}" {
        sopsFile = "${dir}/unlock.sops.yaml";
        inherit key;
        restartUnits = ["docker-standby-unlock.service"];
      });

    virtualisation.oci-containers = {
      backend = "docker";
      containers.standby-unlock = {
        image = "${image.imageName}:${image.imageTag}";
        imageFile = image;
        pull = "never";
        volumes = map (key: "${config.sops.secrets."standby/${key}".path}:/keys/${key}:ro") keys;
        extraOptions = ["--init" "--cap-add=NET_ADMIN" "--tmpfs=/run:mode=0700" "--read-only"];
      };
    };

    # Also come back after the Docker daemon itself was restarted, and never give up.
    systemd.services.docker-standby-unlock = {
      startLimitIntervalSec = 0;
      serviceConfig = {
        Restart = lib.mkForce "always";
        RestartSec = 10;
      };
    };
  };
}
