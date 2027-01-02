{
  pkgs,
  site,
  ...
}: {
  imports = [
    ./hardware-configuration.nix
    ../../../../common/modules/base.nix
    ../../modules/apps.nix
    ../../../../common/modules/authentik-agent.nix
    ../../modules/fluxer.nix
    ../../modules/bots.nix
    ../../modules/backup.nix
  ];

  networking.hostName = "fluxer";

  # Permanent address (VM 117 keeps .171 for chat.<chat-domain>).
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-lan" = {
    matchConfig.Name = "en*";
    address = ["${site.ip.fluxer}/${toString site.lan.prefixLength}"];
    gateway = [site.lan.gateway];
    dns = [site.lan.dns "1.1.1.1"]; # the second one answers while the house DNS server is down
  };

  # Off until cutover: no container starts on boot, so no bot token or Fluxer
  # instance is live on two machines at once. Set to true at cutover.
  apps.live = true;

  # sops-nix decrypts with this VM's SSH host key (its age form is a recipient
  # in ../../.sops.yaml). Secrets land in /run/secrets/<name>; the app secrets
  # are declared by modules/apps.nix in their own formats, so gitops.nix only
  # handles the access token for the private `site` input and the authentik Agent
  # enrollment token (common/modules/authentik-agent.nix reads /var/lib/secrets/...).
  gitops.binarySecrets = ["nix-access-tokens" "authentik-agent-enroll.env"];

  services.qemuGuest.enable = true;

  environment.systemPackages = with pkgs; [
    zstd
    age
    sops
    rclone
    htop
  ];

  # Set to the NixOS release this host was first installed with; do not bump.
  system.stateVersion = "26.11";
}
