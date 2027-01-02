# nix build --impure --expr 'with import <nixpkgs> {}; testers.runNixOSTest ./common/modules/app-lock.test.nix'
{
  name = "app-lock";
  nodes.dns = {
    networking.firewall.enable = false;
    services.dnsmasq = {
      enable = true;
      settings = {
        no-resolv = true;
        conf-dir = "/etc/names";
      };
    };
    systemd.tmpfiles.rules = ["d /etc/names 0755 root root -"];
  };
  nodes.host = {
    pkgs,
    nodes,
    ...
  }: {
    imports = [./app-lock.nix];
    appLock = {
      name = "wiki.example.com";
      units = ["app.service" "job.timer"];
      resolver = nodes.dns.networking.primaryIPAddress;
    };
    systemd.services.app = {
      wantedBy = ["multi-user.target"];
      serviceConfig.ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
    };
    systemd.services.job.script = "true";
    systemd.timers.job = {
      wantedBy = ["timers.target"];
      timerConfig.OnCalendar = "hourly";
    };
  };
  testScript = ''
    def name(ip):
        dns.succeed(f"echo address=/wiki.example.com/{ip} > /etc/names/a")
        dns.succeed("systemctl restart dnsmasq")

    def off():
        host.fail("systemctl is-active app.service")
        host.fail("systemctl is-active job.timer")

    def on():
        host.wait_for_unit("app.service")
        host.wait_for_unit("job.timer")

    dns.start()
    dns.wait_for_unit("dnsmasq")
    name("203.0.113.7")
    host.start()
    on()

    with subtest("locked: stays off when started again, by an update or a restart"):
        host.succeed("app-lock on")
        off()
        host.succeed("systemctl start app.service job.timer")
        off()
        host.shutdown()
        host.start()
        host.wait_for_unit("multi-user.target")
        off()
        host.succeed("app-lock status | grep 'locked since'")

    with subtest("unlocked"):
        host.succeed("app-lock off")
        on()

    with subtest("switched while this host was down"):
        host.shutdown()
        name("104.16.1.1")
        host.start()
        host.wait_for_unit("multi-user.target")
        off()

    with subtest("no DNS: waits, then starts by itself once home is home again"):
        name("203.0.113.7")
        host.succeed("rm /var/lib/app-lock/away")
        host.shutdown()
        dns.succeed("systemctl stop dnsmasq")
        host.start()
        host.wait_until_succeeds("journalctl -b -u app-lock-check | grep 'no answer'")
        off()
        dns.succeed("systemctl start dnsmasq")
        on()
  '';
}
