# authentik Agent: SSH to homelab hosts with the authentik account. Client side only;
# nobody logs in to this machine through authentik (the server side is in
# thelounge/nixos/modules/authentik-agent.nix).
# Set up once with `ak config setup`, then restart the desktop app.
{
  flake.modules.nixos.dev = {pkgs, ...}: let
    ak = pkgs.callPackage ./_authentik-agent.nix {};
  in {
    environment.systemPackages = [ak];

    environment.etc."authentik/config.json".text = builtins.toJSON {
      debug = false;
      domains = "/etc/authentik/domains";
      runtime = "/var/run/authentik";
    };
    systemd.tmpfiles.rules = ["d /etc/authentik/domains 0755 root root -"];

    systemd.services.ak-sysd = {
      description = "authentik sysd";
      wantedBy = ["multi-user.target"];
      after = ["network.target"];
      serviceConfig = {
        ExecStart = "${ak}/bin/ak-sysd agent";
        Restart = "always";
        RuntimeDirectory = "authentik";
        RuntimeDirectoryMode = "0755"; # ak-sysd makes sys.sock 0666 itself; nobody else writes here
      };
    };

    # The desktop app is the user's agent (it serves the SSH agent socket).
    systemd.user.services.authentik-agent-desktop = {
      description = "authentik Agent (desktop)";
      wantedBy = ["graphical-session.target"];
      partOf = ["graphical-session.target"];
      after = ["graphical-session.target"];
      serviceConfig = {
        ExecStart = "${ak}/bin/ak-agent-desktop";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
