# FruitBridge / iFruit Companion (game mods): the page a phone opens to act as the in-game
# phone: TCP 8765 (HTTP) and 8766 (HTTPS), only while the game runs. Open for the home network
# only (site.lan.cidr), not for other networks such as the Talos bridge.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
in {
  flake.modules.nixos.gaming.networking.firewall.extraCommands = "iptables -A nixos-fw -p tcp -s ${site.lan.cidr} --dport 8765:8766 -j nixos-fw-accept";
}
