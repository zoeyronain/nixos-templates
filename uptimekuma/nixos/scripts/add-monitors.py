#!/usr/bin/env python3
"""Add HTTP monitors to Uptime Kuma from a TSV file (name<TAB>url), skipping ones
that already exist (same name or same URL). Dry run unless --apply is given.

The monitor list names real domains, so it lives in the private site repo
(nixos-site: uptimekuma/monitors.tsv), not here.

  nix shell --impure --expr '(builtins.getFlake "nixpkgs").legacyPackages.x86_64-linux.python3.withPackages (p: [p.python-socketio p.websocket-client])' \
    -c python3 scripts/add-monitors.py ~/projects/nixos-site/uptimekuma/monitors.tsv --apply

(`nix shell nixpkgs#python3Packages.…` does not work: it adds the packages to PATH, not
to python3's module path.)

Environment: KUMA_URL (e.g. http://<uptimekuma-ip>:3001) and KUMA_USER. The password
(and a 2FA code, if the account has one) is asked for on the terminal, never taken
from argv or the environment.
"""
import argparse
import getpass
import os
import sys
import threading

import socketio

# Up = anything that proves the app answers: 2xx, redirects (login pages), 401.
ACCEPTED = ["200-299", "300-399", "401"]


def monitor(name, url):
    # Every field Uptime Kuma 2.x's "add" handler reads; unused ones keep their defaults.
    return {
        "type": "http",
        "name": name,
        "url": url,
        "method": "GET",
        "interval": 60,
        "retryInterval": 60,
        "resendInterval": 0,
        "maxretries": 2,
        "timeout": 48,
        "maxredirects": 10,
        "accepted_statuscodes": ACCEPTED,
        "ignoreTls": False,
        "upsideDown": False,
        "expiryNotification": True,
        "notificationIDList": {},
        "dns_resolve_type": "A",
        "dns_resolve_server": "1.1.1.1",
        "proxyId": None,
        "authMethod": None,
        "httpBodyEncoding": "json",
        "conditions": [],
        "kafkaProducerBrokers": [],
        "kafkaProducerSaslOptions": {"mechanism": "None"},
        "rabbitmqNodes": [],
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("tsv")
    ap.add_argument("--apply", action="store_true", help="really add (default: dry run)")
    args = ap.parse_args()

    base = os.environ.get("KUMA_URL")
    user = os.environ.get("KUMA_USER")
    if not base or not user:
        sys.exit("set KUMA_URL and KUMA_USER")

    wanted = []
    with open(args.tsv) as f:
        for line in f:
            line = line.strip()
            if line and not line.startswith("#"):
                name, url = line.split("\t")[:2]
                wanted.append((name.strip(), url.strip()))

    sio = socketio.Client()
    existing = {}
    got_list = threading.Event()

    @sio.on("monitorList")
    def on_list(data):
        existing.update(data)
        got_list.set()

    sio.connect(base, transports=["websocket"])
    password = getpass.getpass(f"Uptime Kuma password for {user}: ")
    res = sio.call("login", {"username": user, "password": password, "token": ""}, timeout=20)
    if res.get("tokenRequired"):
        res = sio.call(
            "login",
            {"username": user, "password": password, "token": input("2FA code: ").strip()},
            timeout=20,
        )
    del password
    if not res.get("ok"):
        sio.disconnect()
        sys.exit(f"login failed: {res.get('msg')}")
    if not got_list.wait(20):
        sio.disconnect()
        sys.exit("no monitor list received")

    names = {m.get("name") for m in existing.values()}
    urls = {(m.get("url") or "").rstrip("/") for m in existing.values()}
    added = skipped = failed = 0
    for name, url in wanted:
        if name in names or url.rstrip("/") in urls:
            print(f"skip   {name} (already there)")
            skipped += 1
            continue
        if not args.apply:
            print(f"would add {name} -> {url}")
            continue
        r = sio.call("add", monitor(name, url), timeout=30)
        if r.get("ok"):
            print(f"added  {name}")
            added += 1
        else:
            print(f"FAILED {name}: {r.get('msg')}")
            failed += 1
    sio.disconnect()
    print(f"done: {added} added, {skipped} skipped, {failed} failed" + ("" if args.apply else " (dry run)"))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
