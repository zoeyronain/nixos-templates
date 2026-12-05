# Beszel agent (carried over from CT 122, same version 0.21.2). The Beszel hub
# connects to this host on :45876 and authenticates with its SSH key pair; KEY is
# the hub's *public* key, so it's fine in the Nix store.
{ ... }:
{
  services.beszel.agent = {
    enable = true;
    openFirewall = true;
    environment = {
      LISTEN = "45876";
      KEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJ+OepJZqUA3rPMNtISQzCCxPWT4Ozdl9hApUfta6Bo4";
    };
  };
}
