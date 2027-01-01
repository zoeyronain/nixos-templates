# Phone companion mods for the game: what a real phone connects to, only while the game runs.
# - iFruit Companion (iggut/gta6-ifruit-companion, has an Android app): TCP 8768 (web page and
#   app download), TCP 9768 (encrypted pairing and stream), UDP 9768 (faster video, optional)
# - FruitBowl's companion (web page only): TCP 8765 (HTTP) and 8766 (HTTPS)
# Open for the home network only (site.lan.cidr), not for other networks such as the Talos bridge.
{inputs, ...}: let
  site = import "${inputs.site}/site.nix";
in {
  flake.modules.nixos.gaming.networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p tcp -s ${site.lan.cidr} -m multiport --dports 8765,8766,8768,9768 -j nixos-fw-accept
    iptables -A nixos-fw -p udp -s ${site.lan.cidr} --dport 9768 -j nixos-fw-accept
  '';
}
