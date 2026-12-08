# flake-parts plumbing: supported systems and the `flake.modules.<class>.<aspect>`
# option every feature file writes its NixOS / Home Manager modules into.
{inputs, ...}: {
  imports = [inputs.flake-parts.flakeModules.modules];

  systems = ["x86_64-linux"];
}
