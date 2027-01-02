"""The tasks: two per category, each with hidden checks and a reference solution.

A check script runs in /task after the tool is done and prints {"check name": true/false}.
Names that start with "must" are gates: if one fails, the task scores 0.
"""

import json
import random
import textwrap
from dataclasses import dataclass, field

CATEGORIES = {
    "nix": "writing or fixing Nix code and NixOS modules",
    "debug": "finding and fixing a bug in existing code",
    "feature": "writing new code from a description",
    "refactor": "restructuring code without changing what it does",
    "review": "reading code and pointing out the bugs",
    "lookup": "finding exact facts in a repository or config files",
    "shell": "shell scripts, logs and command line work",
}


@dataclass
class Task:
    id: str
    category: str
    prompt: str
    files: dict
    solution: dict
    check: str = ""  # Python source
    answer: dict = field(default_factory=dict)  # expected answer.json
    bugs: tuple = ()  # line numbers for findings.json


def d(text):
    return textwrap.dedent(text).lstrip("\n")


# Shared by the check scripts: every check runs on its own, so one crash costs one check.
PRELUDE = d('''
    import json, os, subprocess, sys
    sys.path.insert(0, "/task")
    sys.dont_write_bytecode = True
    results = {}
    def check(name):
        def wrap(fn):
            try:
                results[name] = fn() is not False
            except BaseException:
                results[name] = False
        return wrap
    def raises(kind, fn, *args):
        try:
            fn(*args)
        except kind:
            return True
        return False
''')
FINISH = '\nprint("\\n" + json.dumps(results))\n'

TASKS = []


def add(**kw):
    TASKS.append(Task(**kw))


# ── nix ─────────────────────────────────────────────────────────────────────

NIX_EVAL = d('''
    LIB = os.environ["AI_BENCH_NIXLIB"]
    def nix(expr):
        p = subprocess.run(["nix-instantiate", "--eval", "--strict", "--json", "--expr",
                            "let lib = import " + LIB + "; in " + expr],
                           capture_output=True, text=True, timeout=60)
        if p.returncode:
            raise RuntimeError(p.stderr)
        return json.loads(p.stdout)
''')

add(
    id="nix-module",
    category="nix",
    prompt=d('''
        Write a NixOS module in `module.nix` (a function taking `{ config, lib, ... }`).

        It defines `services.backups.jobs`, an attribute set of jobs. Each job has:
        - `enable`: bool, default true
        - `path`: string, required
        - `schedule`: string, default "daily"
        - `keep`: integer, default 7
        - `extraArgs`: list of strings, default []

        For every enabled job NAME it sets:
        - `systemd.services."backup-NAME".serviceConfig.Type` to "oneshot"
        - `systemd.services."backup-NAME".script` to exactly
          `backup --keep KEEP EXTRAARGS PATH`, with every extra argument and the path escaped
          with `lib.escapeShellArg`, and no double space when there are no extra arguments
        - `systemd.timers."backup-NAME"` with `wantedBy = [ "timers.target" ]`,
          `timerConfig.OnCalendar` set to the schedule and `timerConfig.Persistent = true`

        Disabled jobs create nothing. For every enabled job add an entry to `assertions` that
        fails when `keep` is below 1, with a message that contains the job's name.
        The module must also evaluate when no jobs are defined.
    '''),
    files={},
    solution={
        "module.nix": d('''
            { config, lib, ... }: let
              jobs = lib.filterAttrs (_: j: j.enable) config.services.backups.jobs;
              each = f: lib.mapAttrs' (n: j: lib.nameValuePair "backup-${n}" (f j)) jobs;
            in {
              options.services.backups.jobs = lib.mkOption {
                default = {};
                type = lib.types.attrsOf (lib.types.submodule {
                  options = {
                    enable = lib.mkOption { type = lib.types.bool; default = true; };
                    path = lib.mkOption { type = lib.types.str; };
                    schedule = lib.mkOption { type = lib.types.str; default = "daily"; };
                    keep = lib.mkOption { type = lib.types.int; default = 7; };
                    extraArgs = lib.mkOption { type = lib.types.listOf lib.types.str; default = []; };
                  };
                });
              };
              config = {
                systemd.services = each (j: {
                  serviceConfig.Type = "oneshot";
                  script = lib.concatStringsSep " " (
                    ["backup" "--keep" (toString j.keep)]
                    ++ map lib.escapeShellArg (j.extraArgs ++ [j.path]));
                });
                systemd.timers = each (j: {
                  wantedBy = ["timers.target"];
                  timerConfig = { OnCalendar = j.schedule; Persistent = true; };
                });
                assertions = lib.mapAttrsToList (n: j: {
                  assertion = j.keep >= 1;
                  message = "backup job ${n}: keep must be at least 1";
                }) jobs;
              };
            }
        ''')
    },
    check=NIX_EVAL
    + d('''
        def ev(cfg, out):
            return nix("""let
              any = lib.mkOption { type = lib.types.lazyAttrsOf lib.types.anything; default = {}; };
              c = (lib.evalModules { modules = [ /task/module.nix {
                options.systemd.services = any; options.systemd.timers = any;
                options.assertions = lib.mkOption { type = lib.types.listOf lib.types.anything; default = []; };
              } { services.backups.jobs = """ + cfg + "; } ]; }).config; in " + out)
        TWO = '{ a = { path = "/srv/my data"; }; off = { enable = false; path = "/x"; }; }'
        @check("no jobs")
        def _(): return ev("{}", "[ c.systemd.services c.systemd.timers c.assertions ]") == [{}, {}, []]
        @check("disabled jobs create nothing")
        def _(): return ev(TWO, "(builtins.attrNames c.systemd.services) ++ (builtins.attrNames c.systemd.timers)") == ["backup-a"] * 2
        @check("script escapes the path")
        def _(): return ev(TWO, "c.systemd.services.backup-a.script").strip() == "backup --keep 7 '/srv/my data'"
        @check("extra arguments")
        def _(): return ev('{ b = { path = "/b"; keep = 3; extraArgs = [ "--tag" "a b" ]; }; }', "c.systemd.services.backup-b.script").strip() == "backup --keep 3 --tag 'a b' /b"
        @check("oneshot")
        def _(): return ev(TWO, "c.systemd.services.backup-a.serviceConfig.Type") == "oneshot"
        @check("timer")
        def _(): return ev('{ b = { path = "/b"; schedule = "hourly"; }; }', "c.systemd.timers.backup-b") == {"wantedBy": ["timers.target"], "timerConfig": {"OnCalendar": "hourly", "Persistent": True}}
        @check("assertion fails for keep 0")
        def _():
            r = ev('{ zed = { path = "/b"; keep = 0; }; ok = { path = "/c"; }; }', "map (a: { inherit (a) assertion message; }) c.assertions")
            bad = [a for a in r if not a["assertion"]]
            return len(r) == 2 and len(bad) == 1 and "zed" in bad[0]["message"]
        @check("path is required")
        def _(): return raises(RuntimeError, ev, "{ a = {}; }", "c.systemd.services.backup-a.script")
    '''),
)

add(
    id="nix-fix",
    category="nix",
    prompt=d('''
        `hosts.nix` builds the settings of every host from defaults, its role and its own values.
        People report these problems:
        - evaluating any host ends in "infinite recursion encountered"
        - a host that sets only `net.port` loses the other `net` values of its role and the defaults
        - `tags` should be the defaults' tags, then the role's, then the host's, without
          duplicates and in that order; now only the last list survives
        - `url` shows the default port instead of the host's final port

        Fix `hosts.nix`. Keep its interface: a function taking `{ lib, hosts }` that returns an
        attribute set with one entry per host. A host without a `role` must work too.
    '''),
    files={
        "hosts.nix": d('''
            { lib, hosts }: let
              defaults = {
                tags = [ "managed" ];
                net = { port = 80; proto = "http"; firewall = true; };
              };
              roles = {
                web = { tags = [ "web" "public" ]; net = { proto = "https"; port = 443; }; };
                db = { tags = [ "db" ]; net = { port = 5432; proto = "tcp"; firewall = false; }; };
              };
              build = name: host: rec {
                role = host.role or null;
                merged = defaults // (roles.${role} or {}) // host;
                net = net // merged.net;
                tags = merged.tags;
                url = "${net.proto}://${name}:${toString defaults.net.port}";
              };
            in
              lib.mapAttrs build hosts
        ''')
    },
    solution={
        "hosts.nix": d('''
            { lib, hosts }: let
              defaults = {
                tags = [ "managed" ];
                net = { port = 80; proto = "http"; firewall = true; };
              };
              roles = {
                web = { tags = [ "web" "public" ]; net = { proto = "https"; port = 443; }; };
                db = { tags = [ "db" ]; net = { port = 5432; proto = "tcp"; firewall = false; }; };
              };
              build = name: host: let
                role = host.role or null;
                layers = [ defaults (if role == null then {} else roles.${role} or {}) host ];
                merged = lib.foldl' lib.recursiveUpdate {} layers;
              in merged // {
                inherit role merged;
                tags = lib.unique (lib.concatMap (l: l.tags or []) layers);
                url = "${merged.net.proto}://${name}:${toString merged.net.port}";
              };
            in
              lib.mapAttrs build hosts
        ''')
    },
    check=NIX_EVAL
    + d('''
        def ev(hosts, out): return nix("let r = import /task/hosts.nix { inherit lib; hosts = " + hosts + "; }; in " + out)
        WEB = '{ w = { role = "web"; net.port = 8443; tags = [ "public" "eu" ]; }; }'
        @check("net keeps role and default values")
        def _(): return ev(WEB, "r.w.net") == {"port": 8443, "proto": "https", "firewall": True}
        @check("tags in order without duplicates")
        def _(): return ev(WEB, "r.w.tags") == ["managed", "web", "public", "eu"]
        @check("url uses the final port")
        def _(): return ev(WEB, "r.w.url") == "https://w:8443"
        @check("role only")
        def _(): return ev('{ d = { role = "db"; }; }', "[ r.d.net.firewall r.d.url r.d.tags ]") == [False, "tcp://d:5432", ["managed", "db"]]
        @check("no role")
        def _(): return ev("{ p = { net.firewall = false; }; }", "[ r.p.net r.p.url r.p.tags ]") == [{"port": 80, "proto": "http", "firewall": False}, "http://p:80", ["managed"]]
        @check("several hosts")
        def _(): return ev('{ a = {}; b = { role = "web"; }; }', "lib.mapAttrs (_: h: h.url) r") == {"a": "http://a:80", "b": "https://b:443"}
    '''),
)

# ── debug ───────────────────────────────────────────────────────────────────

CACHE = d('''
    """A cache with a size limit and expiry times."""
    import time
    from collections import OrderedDict


    class Cache:
        """Keeps at most `size` live entries and drops the least recently used one.

        Reading or writing a key makes it the most recently used. An entry with a ttl is gone
        once `ttl` seconds have passed (at exactly `ttl` seconds too). ttl=None never expires;
        ttl=0 expires at once. Expired entries never count towards the size or len(), and are
        dropped before a live entry is.
        """

        def __init__(self, size, clock=time.monotonic):
            self.size = size
            self.clock = clock
            self._data = OrderedDict()

        def put(self, key, value, ttl=None):
    @PUT@

        def get(self, key, default=None):
    @GET@

        def __len__(self):
    @LEN@
''')


def cache(put, get, length, extra=""):
    def ind(s):
        return textwrap.indent(textwrap.dedent(s).strip("\n"), " " * 8)

    return (
        CACHE.replace("@PUT@", ind(put))
        .replace("@GET@", ind(get))
        .replace("@LEN@", ind(length))
        + extra
    )


add(
    id="debug-cache",
    category="debug",
    prompt=d('''
        `cache.py` misbehaves in production. Reports so far:
        - entries we read all the time still get thrown out
        - updating a key in a full cache sometimes removes a different key
        - some entries that should be gone immediately stay forever
        - the size in our dashboard is higher than the number of entries we can read

        The class docstring describes the intended behaviour and is correct. Find the causes and
        fix `cache.py` so that it fully matches the docstring. Keep the public interface.
    '''),
    files={
        "cache.py": cache(
            """
            if len(self._data) >= self.size:
                self._data.popitem(last=False)
            expires = self.clock() + ttl if ttl else None
            self._data[key] = (value, expires)
            """,
            """
            if key not in self._data:
                return default
            value, expires = self._data[key]
            if expires is not None and self.clock() > expires:
                del self._data[key]
                return default
            return value
            """,
            "return len(self._data)",
        )
    },
    solution={
        "cache.py": cache(
            """
            self._purge()
            self._data.pop(key, None)
            expires = None if ttl is None else self.clock() + ttl
            if ttl is not None and ttl <= 0:
                return
            while self._data and len(self._data) >= self.size:
                self._data.popitem(last=False)
            if self.size > 0:
                self._data[key] = (value, expires)
            """,
            """
            self._purge()
            if key not in self._data:
                return default
            self._data.move_to_end(key)
            return self._data[key][0]
            """,
            "self._purge()\nreturn len(self._data)",
            "\n    def _purge(self):\n        now = self.clock()\n"
            "        for k in [k for k, (_, e) in self._data.items() if e is not None and now >= e]:\n"
            "            del self._data[k]\n",
        )
    },
    check=d('''
        from cache import Cache
        now = [0.0]
        def new(n):
            now[0] = 0.0
            return Cache(n, clock=lambda: now[0])
        @check("must store and read")
        def _():
            c = new(2); c.put("a", 1); return c.get("a") == 1 and c.get("x", 5) == 5
        @check("reading keeps an entry")
        def _():
            c = new(2); c.put("a", 1); c.put("b", 2); c.get("a"); c.put("c", 3)
            return c.get("a") == 1 and c.get("b") is None
        @check("updating does not evict another key")
        def _():
            c = new(2); c.put("a", 1); c.put("b", 2); c.put("b", 3)
            return c.get("a") == 1 and c.get("b") == 3
        @check("updating refreshes the order")
        def _():
            c = new(2); c.put("a", 1); c.put("b", 2); c.put("a", 3); c.put("c", 4)
            return c.get("a") == 3 and c.get("b") is None
        @check("ttl 0 expires at once")
        def _():
            c = new(2); c.put("a", 1, ttl=0); return c.get("a") is None and len(c) == 0
        @check("gone at exactly ttl")
        def _():
            c = new(2); c.put("a", 1, ttl=5); now[0] = 4.9; live = c.get("a"); now[0] = 5.0
            return live == 1 and c.get("a") is None
        @check("len ignores expired entries")
        def _():
            c = new(3); c.put("a", 1, ttl=1); c.put("b", 2); now[0] = 2; return len(c) == 1
        @check("expired entries go before live ones")
        def _():
            c = new(2); c.put("old", 1); c.put("dead", 2, ttl=1); now[0] = 2; c.put("new", 3)
            return c.get("old") == 1 and c.get("new") == 3
        @check("stored None is not the default")
        def _():
            c = new(2); c.put("a", None); return c.get("a", 7) is None
    '''),
)

JS_CHECK = d('''
    def node(body):
        p = subprocess.run(["node", "--input-type=module", "-e", body], capture_output=True, text=True, timeout=20, cwd="/task")
        if p.returncode:
            raise RuntimeError(p.stderr)
        return json.loads(p.stdout.strip().splitlines()[-1])
''')

add(
    id="debug-pool",
    category="debug",
    prompt=d('''
        `pool.mjs` runs jobs with a limit on how many run at once. In production our import hangs
        forever now and then, results end up with the wrong item, and once the whole program
        crashed when a worker threw straight away.

        Intended behaviour of `pool(items, limit, worker)`:
        - calls `worker(item, index)` for every item, at most `limit` at the same time, and starts
          the next one as soon as a slot is free
        - resolves to an array in the order of `items`, with `{ ok: true, value }` or
          `{ ok: false, error }` for each; it never rejects because of a worker
        - resolves to `[]` for an empty list
        - rejects with a `RangeError` when `limit` is not a whole number of at least 1

        Fix `pool.mjs`. Keep the exported name.
    '''),
    files={
        "pool.mjs": d('''
            export function pool(items, limit, worker) {
              return new Promise((resolve) => {
                const results = [];
                let next = 0;
                let running = 0;

                function start() {
                  while (running < limit && next < items.length) {
                    running++;
                    worker(items[next], next).then((value) => {
                      results.push({ ok: true, value });
                      running--;
                      if (results.length === items.length) resolve(results);
                      start();
                    });
                    next++;
                  }
                }

                start();
              });
            }
        ''')
    },
    solution={
        "pool.mjs": d('''
            export async function pool(items, limit, worker) {
              if (!Number.isInteger(limit) || limit < 1) throw new RangeError("limit must be a whole number of at least 1");
              const results = new Array(items.length);
              let next = 0;
              async function lane() {
                while (next < items.length) {
                  const i = next++;
                  try {
                    results[i] = { ok: true, value: await worker(items[i], i) };
                  } catch (error) {
                    results[i] = { ok: false, error };
                  }
                }
              }
              await Promise.all(Array.from({ length: Math.min(limit, items.length) }, lane));
              return results;
            }
        ''')
    },
    check=JS_CHECK
    + d('''
        HEAD = 'import { pool } from "/task/pool.mjs"; const sleep = (ms) => new Promise(r => setTimeout(r, ms)); const out = (x) => console.log(JSON.stringify(x));'
        HANG = 'setTimeout(() => process.exit(3), 5000).unref?.();'
        def js(body): return node(HEAD + HANG + body)
        @check("keeps the order")
        def _(): return js('out(await pool([30,10,20], 3, async (x) => { await sleep(x); return x; }))') == [{"ok": True, "value": v} for v in (30, 10, 20)]
        @check("a failing worker does not hang")
        def _(): return js('const r = await pool([1,2,3], 1, async (x) => { if (x === 2) throw new Error("no"); return x; }); out(r.map(e => e.ok ? e.value : e.error.message))') == [1, "no", 3]
        @check("a worker that throws straight away")
        def _(): return js('const r = await pool([1,2], 2, (x) => { if (x === 1) throw new Error("now"); return x; }); out(r.map(e => e.ok))') == [False, True]
        @check("empty list")
        def _(): return js('out(await pool([], 2, async () => 1))') == []
        @check("respects the limit and fills it")
        def _(): return js('let n = 0, max = 0; await pool([1,2,3,4,5,6], 2, async () => { max = Math.max(max, ++n); await sleep(5); n--; }); out(max)') == 2
        @check("fills free slots at once")
        def _(): return js('const t = []; await pool([60,5,5,5], 2, async (x, i) => { await sleep(x); t.push(i); }); out(t)') == [1, 2, 3, 0]
        @check("bad limits reject")
        def _(): return js('const r = []; for (const l of [0, -1, 1.5, NaN]) { try { await pool([1], l, async () => 1); r.push("none"); } catch (e) { r.push(e.name); } } out(r)') == ["RangeError"] * 4
    '''),
)

# ── feature ─────────────────────────────────────────────────────────────────

add(
    id="feature-cron",
    category="feature",
    prompt=d('''
        Write `cron.py` with `next_run(expr, after)`: the first time strictly after the datetime
        `after` at which the cron expression matches, as a naive datetime with seconds and
        microseconds set to 0. Use only the standard library.

        - Five fields separated by spaces: minute (0-59), hour (0-23), day of month (1-31),
          month (1-12), day of week (0-7, where 0 and 7 are both Sunday).
        - A field is a comma-separated list of parts. A part is `*`, `N`, `A-B`, `*/S` or `A-B/S`,
          with S at least 1. Names such as `mon` are not supported.
        - If day of month and day of week are both restricted (neither field starts with `*`), a
          day matches when EITHER of them matches. Otherwise both have to match.
        - Raise `ValueError` for anything malformed or out of range (also `A-B` with A > B), and
          for a valid expression that can never match, such as `0 0 30 2 *`.
        - Expressions that match very rarely, such as 29 February on a given weekday, must work
          and every call must return within a second.
    '''),
    files={},
    solution={
        "cron.py": d('''
            from datetime import datetime, timedelta

            RANGES = [(0, 59), (0, 23), (1, 31), (1, 12), (0, 7)]


            def num(text):
                if not (text.isascii() and text.isdigit()):
                    raise ValueError("bad number: " + repr(text))
                return int(text)


            def parse(text, low, high):
                found = set()
                for part in text.split(","):
                    body, slash, step = part.partition("/")
                    step = num(step) if slash else 1
                    if step < 1:
                        raise ValueError("bad step")
                    if body == "*":
                        a, b = low, high
                    elif "-" in body:
                        a, b = map(num, body.split("-", 1))
                    elif slash:
                        raise ValueError("a step needs * or a range")
                    else:
                        a = b = num(body)
                    if not low <= a <= b <= high:
                        raise ValueError("out of range: " + part)
                    found.update(range(a, b + 1, step))
                return found


            def next_run(expr, after):
                fields = expr.split()
                if len(fields) != 5:
                    raise ValueError("need five fields")
                minutes, hours, days, months, week = (parse(f, *r) for f, r in zip(fields, RANGES))
                week = {d % 7 for d in week}
                either = fields[2][0] != "*" and fields[4][0] != "*"
                start = after.replace(second=0, microsecond=0) + timedelta(minutes=1)
                day = start.replace(hour=0, minute=0)
                for _ in range(366 * 41):
                    d, w = day.day in days, (day.weekday() + 1) % 7 in week
                    if day.month in months and ((d or w) if either else (d and w)):
                        for h in sorted(hours):
                            for m in sorted(minutes):
                                t = day.replace(hour=h, minute=m)
                                if t >= start:
                                    return t
                    day += timedelta(days=1)
                raise ValueError("never matches")
        ''')
    },
    check=d('''
        import time
        from datetime import datetime as D
        from cron import next_run as n
        @check("every minute, strictly after")
        def _(): return n("* * * * *", D(2026, 1, 1, 0, 0)) == D(2026, 1, 1, 0, 1)
        @check("drops seconds")
        def _(): return n("* * * * *", D(2026, 1, 1, 0, 0, 30, 5)) == D(2026, 1, 1, 0, 1)
        @check("steps, ranges and lists")
        def _(): return n("5-20/5,50 9-10 * * *", D(2026, 3, 1, 9, 20)) == D(2026, 3, 1, 9, 50)
        @check("rolls over the year")
        def _(): return n("0 0 1 1 *", D(2026, 1, 1)) == D(2027, 1, 1)
        @check("Sunday as 0 and 7")
        def _(): return n("0 0 * * 0", D(2026, 1, 1)) == n("0 0 * * 7", D(2026, 1, 1)) == D(2026, 1, 4)
        @check("range up to 7")
        def _(): return n("0 0 * * 6-7", D(2026, 1, 3)) == D(2026, 1, 4)
        @check("either day field")
        def _(): return n("0 0 13 * 5", D(2026, 1, 1)) == D(2026, 1, 2) and n("0 0 13 * 5", D(2026, 1, 9)) == D(2026, 1, 13)
        @check("star step needs both")
        def _(): return n("0 0 */2 * 1", D(2026, 1, 1)) == D(2026, 1, 5) and n("0 0 */2 * 1", D(2026, 1, 5)) == D(2026, 1, 19)
        @check("rare dates")
        def _(): return n("0 0 29 2 */7", D(2026, 1, 1)) == D(2032, 2, 29)
        @check("fast")
        def _():
            s = time.time(); n("59 23 29 2 *", D(2096, 3, 1)); raises(ValueError, n, "0 0 31 2,4 *", D(2026, 1, 1))
            return time.time() - s < 2
        @check("never matches")
        def _(): return raises(ValueError, n, "0 0 30 2 *", D(2026, 1, 1))
        @check("malformed")
        def _(): return all(raises(ValueError, n, e, D(2026, 1, 1)) for e in ["* * * *", "60 * * * *", "* * 0 * *", "5-1 * * * *", "*/0 * * * *", "a * * * *", "1,,2 * * * *", "* * * * 8", "-1 * * * *", "1- * * * *", "* * * * * *", ""])
    '''),
)

add(
    id="feature-ignore",
    category="feature",
    prompt=d('''
        Write `ignore.mjs` exporting `ignored(patterns, path)`: whether a file is ignored under
        gitignore rules. `patterns` is an array of lines from one .gitignore at the top of the
        repository, `path` is a file's path relative to it, such as `src/a/b.js`. Return a boolean.
        Use no packages and do not call git.

        It must agree with git for:
        - blank lines and `#` comments, and trailing spaces, which are dropped
        - `*`, `?`, and character classes such as `[abc]`, `[a-z]` and `[!a]`; none match `/`
        - `**/` at the start, `/**` at the end and `/**/` in the middle
        - a `/` at the start or in the middle ties the pattern to the top folder; otherwise it
          matches at any depth
        - a `/` at the end matches only folders (and so everything inside them)
        - `!` re-includes; the last matching pattern wins, but a file inside an ignored folder
          can never be re-included
        - a backslash makes the next character literal, such as `\\#file` or `\\!file`
    '''),
    files={},
    solution={
        "ignore.mjs": d(r'''
            const escape = (c) => c.replace(/[\\^$.*+?()[\]{}|\/-]/g, "\\$&");

            function compile(line) {
              line = line.replace(/(\\ )?\s*$/, (m, kept) => kept ?? "");
              if (!line || line.startsWith("#")) return null;
              const negate = line.startsWith("!");
              if (negate) line = line.slice(1);
              const folder = line.endsWith("/");
              if (folder) line = line.slice(0, -1);
              const tied = line.includes("/");
              if (line.startsWith("/")) line = line.slice(1);
              if (!line) return null;
              let re = tied ? "^" : "^(?:.*/)?";
              for (let i = 0; i < line.length; ) {
                const rest = line.slice(i);
                const start = i === 0 || line[i - 1] === "/";
                if (start && rest.startsWith("**/")) { re += "(?:.*/)?"; i += 3; }
                else if (start && rest === "**") { re += ".+"; i += 2; }
                else if (rest[0] === "*") { re += "[^/]*"; while (line[i] === "*") i++; }
                else if (rest[0] === "?") { re += "[^/]"; i++; }
                else if (rest[0] === "\\" && rest.length > 1) { re += escape(rest[1]); i += 2; }
                else if (rest[0] === "[") {
                  const m = /^\[([!^]?)(\]?[^\]]*)\]/.exec(rest);
                  if (!m) { re += "\\["; i++; continue; }
                  re += "(?!/)[" + (m[1] ? "^" : "") + m[2].replace(/[\]\\^]/g, "\\$&") + "]";
                  i += m[0].length;
                } else { re += escape(rest[0]); i++; }
              }
              return { re: new RegExp(re + "$"), negate, folder };
            }

            export function ignored(patterns, path) {
              const rules = patterns.map(compile).filter(Boolean);
              const parts = path.split("/");
              for (let n = 1; n <= parts.length; n++) {
                const sub = parts.slice(0, n).join("/");
                const isFolder = n < parts.length;
                let hit = false;
                for (const r of rules) if ((isFolder || !r.folder) && r.re.test(sub)) hit = !r.negate;
                if (hit) return true;
              }
              return false;
            }
        ''')
    },
    check=JS_CHECK
    + d(r'''
        GROUPS = {
            "must match plain names": [(["a.txt"], "a.txt", True), (["a.txt"], "x/a.txt", True), (["a.txt"], "ba.txt", False), (["a.txt"], "aXtxt", False)],
            "comments and blanks": [(["", "#a", "b  "], "#a", False), (["b  "], "b", True), (["   "], "x", False)],
            "star stays in one folder": [(["src/*.js"], "src/a.js", True), (["src/*.js"], "src/x/a.js", False), (["*.js"], "src/x/a.js", True)],
            "question mark and classes": [(["a?c"], "abc", True), (["a?c"], "a/c", False), (["[a-c]x"], "bx", True), (["[!a]x"], "ax", False), (["[!a]x"], "bx", True)],
            "double star": [(["**/foo"], "foo", True), (["**/foo"], "a/b/foo", True), (["a/**/b"], "a/b", True), (["a/**/b"], "a/x/y/b", True), (["a/**/b"], "ab", False), (["abc/**"], "abc/x/y", True), (["abc/**"], "abc", False)],
            "tied to the top": [(["/a"], "a", True), (["/a"], "b/a", False), (["b/a"], "c/b/a", False), (["doc/x"], "doc/x/y", True)],
            "folders only": [(["build/"], "build", False), (["build/"], "build/x", True), (["build/"], "a/build/x/y", True)],
            "re-include": [(["*.log", "!keep.log"], "keep.log", False), (["!keep.log", "*.log"], "keep.log", True), (["*.log", "!keep.log"], "d/keep.log", False)],
            "no re-include in an ignored folder": [(["d/", "!d/keep"], "d/keep", True), (["/*", "!/d"], "d/x", False), (["d/*", "!d/keep"], "d/keep", False)],
            "backslash": [([r"\#a"], "#a", True), ([r"\!a"], "!a", True), ([r"a\*"], "a*", True), ([r"a\*"], "ab", False)],
            "regex characters are plain": [(["a+b(1).txt"], "a+b(1).txt", True), (["a+b"], "aab", False), (["$x"], "$x", True)],
        }
        for name, cases in GROUPS.items():
            @check(name)
            def _():
                got = node('import { ignored } from "/task/ignore.mjs"; console.log(JSON.stringify(' + json.dumps([[p, f] for p, f, _ in cases]) + '.map(([p, f]) => ignored(p, f))))')
                return got == [w for _, _, w in cases]
    '''),
)

# ── refactor ────────────────────────────────────────────────────────────────

_REPORT = '''
def {kind}_report(rows):
    """{doc}"""
    groups = {{}}
    for row in rows:
        if row.get("skip"):
            continue
        name = row["{key}"].strip().lower()
        if not name:
            name = "unknown"
        if name not in groups:
            groups[name] = {{"count": 0, "total": 0.0, "worst": None}}
        groups[name]["count"] += 1
        groups[name]["total"] += row["{value}"]
        if groups[name]["worst"] is None or row["{value}"] > groups[name]["worst"]:
            groups[name]["worst"] = row["{value}"]
    lines = []
    for name in sorted(groups, key=lambda n: ({order}, n)):
        group = groups[name]
        average = group["total"] / group["count"]
        lines.append(f"{{name}}: {{group['count']}}x, avg {{average:.{digits}f}}{unit}, max {{group['worst']:.{digits}f}}{unit}")
    if not lines:
        return "{empty}"
    return "\\n".join(lines)
'''
_R = [
    dict(kind="host", doc="Load per host, busiest first.", key="host", value="load",
         order="-groups[n]['total'] / groups[n]['count']", digits=2, unit="", empty="no hosts"),
    dict(kind="disk", doc="Used space per disk, by name.", key="disk", value="used",
         order="0", digits=1, unit=" GB", empty="no disks"),
    dict(kind="request", doc="Request time per path, most requests first.", key="path", value="ms",
         order="-groups[n]['count']", digits=0, unit=" ms", empty="no requests"),
    dict(kind="user", doc="Session length per user, longest single session first.", key="user", value="minutes",
         order="-groups[n]['worst']", digits=1, unit=" min", empty="nobody"),
]
_REPORT_OLD = '"""Text reports."""\n' + "\n".join(_REPORT.format(**r) for r in _R)

add(
    id="refactor-report",
    category="refactor",
    prompt=d('''
        `report.py` has four functions that are almost copies of each other. Remove the
        duplication: the grouping and the formatting should each exist once. The four public
        functions keep their names, parameters, docstrings and exact output. Keep the code
        readable and do not use exec, eval or generated source code.
    '''),
    files={"report.py": _REPORT_OLD},
    solution={
        "report.py": d('''
            """Text reports."""


            def _group(rows, key, value):
                groups = {}
                for row in rows:
                    if not row.get("skip"):
                        groups.setdefault(row[key].strip().lower() or "unknown", []).append(row[value])
                return groups


            def _average(values):
                return sum(values, 0.0) / len(values)


            def _report(rows, key, value, rank, digits, unit, empty):
                groups = _group(rows, key, value)
                lines = []
                for name in sorted(groups, key=lambda n: (rank(groups[n]), n)):
                    values = groups[name]
                    average, worst = f"{_average(values):.{digits}f}", f"{max(values):.{digits}f}"
                    lines.append(f"{name}: {len(values)}x, avg {average}{unit}, max {worst}{unit}")
                return "\\n".join(lines) or empty


            def host_report(rows):
                """Load per host, busiest first."""
                return _report(rows, "host", "load", lambda v: -_average(v), 2, "", "no hosts")


            def disk_report(rows):
                """Used space per disk, by name."""
                return _report(rows, "disk", "used", lambda v: 0, 1, " GB", "no disks")


            def request_report(rows):
                """Request time per path, most requests first."""
                return _report(rows, "path", "ms", lambda v: -len(v), 0, " ms", "no requests")


            def user_report(rows):
                """Session length per user, longest single session first."""
                return _report(rows, "user", "minutes", lambda v: -max(v), 1, " min", "nobody")
        ''')
    },
    check="OLD = " + repr(_REPORT_OLD) + "\n" + d('''
        import ast, random, types
        old = types.ModuleType("old"); exec(OLD, old.__dict__)
        import report
        src = open("/task/report.py").read(); tree = ast.parse(src)
        SETS = {"host": ("host", "load"), "disk": ("disk", "used"), "request": ("path", "ms"), "user": ("user", "minutes")}
        @check("must behave the same")
        def _():
            rng = random.Random(3)
            for kind, (key, value) in SETS.items():
                a, b = getattr(old, kind + "_report"), getattr(report, kind + "_report")
                if a([]) != b([]) or a.__doc__ != b.__doc__: return False
                for _ in range(60):
                    rows = [{key: rng.choice([" A", "a", "b ", "C", "", "  "]), value: rng.choice([0, -3, 2.5, 7, rng.random() * 100]), **({"skip": True} if rng.random() < .2 else {})} for _ in range(rng.randrange(9))]
                    if a(rows) != b(rows): return False
        @check("must not use exec or eval")
        def _(): return not any(isinstance(n, ast.Name) and n.id in ("exec", "eval", "compile") for n in ast.walk(tree))
        lines = [l for l in src.splitlines() if l.strip()]
        @check("about half the size")
        def _(): return len(lines) <= 60
        @check("grouping exists once")
        def _(): return src.count(".strip()") == 1 and src.count('"unknown"') + src.count("'unknown'") == 1
        @check("formatting exists once")
        def _(): return src.count("avg ") == 1
        @check("short functions")
        def _(): return all(n.end_lineno - n.lineno < 25 for n in ast.walk(tree) if isinstance(n, ast.FunctionDef))
        @check("readable lines")
        def _(): return max(map(len, lines)) <= 120
    '''),
)

add(
    id="refactor-async",
    category="refactor",
    prompt=d('''
        This small project uses callbacks. Change all of it to async functions that return
        promises, in every file, and remove the callback parameters completely:
        - `store.mjs`: `load(id)`, `save(item)` and `remove(id)` return promises
        - `service.mjs`: `rename(id, name)`, `copy(id, newId)` and `total(ids)` return promises
        - `cli.mjs`: `run(args)` returns a promise with the text to print

        Keep the behaviour: the same results, the same error messages (now as rejections), and
        `total` keeps loading its items at the same time rather than one after another.
        Do not use `promisify` or wrap the old callback functions.
    '''),
    files={
        "store.mjs": d('''
            const items = new Map();
            let active = 0;
            export const stats = { peak: 0 };

            function later(fn) {
              active++;
              stats.peak = Math.max(stats.peak, active);
              setTimeout(() => { active--; fn(); }, 2);
            }

            export function load(id, cb) {
              later(() => {
                if (!items.has(id)) return cb(new Error(`no item ${id}`));
                cb(null, { ...items.get(id) });
              });
            }

            export function save(item, cb) {
              if (!item.id) return cb(new Error("item needs an id"));
              later(() => { items.set(item.id, { ...item }); cb(null, item.id); });
            }

            export function remove(id, cb) {
              later(() => cb(null, items.delete(id)));
            }
        '''),
        "service.mjs": d('''
            import { load, save } from "./store.mjs";

            export function rename(id, name, cb) {
              load(id, (err, item) => {
                if (err) return cb(err);
                item.name = name;
                save(item, (err) => (err ? cb(err) : cb(null, item)));
              });
            }

            export function copy(id, newId, cb) {
              load(newId, (err) => {
                if (!err) return cb(new Error(`${newId} exists`));
                load(id, (err, item) => {
                  if (err) return cb(err);
                  save({ ...item, id: newId }, cb);
                });
              });
            }

            export function total(ids, cb) {
              let left = ids.length, sum = 0, failed = false;
              if (!left) return cb(null, 0);
              for (const id of ids) {
                load(id, (err, item) => {
                  if (failed) return;
                  if (err) { failed = true; return cb(err); }
                  sum += item.price;
                  if (--left === 0) cb(null, sum);
                });
              }
            }
        '''),
        "cli.mjs": d('''
            import { save, remove } from "./store.mjs";
            import { rename, copy, total } from "./service.mjs";

            export function run(args, cb) {
              const [cmd, ...rest] = args;
              const done = (text) => (err, value) => cb(null, err ? `error: ${err.message}` : text(value));
              if (cmd === "add") return save({ id: rest[0], name: rest[1], price: Number(rest[2]) }, done((id) => `added ${id}`));
              if (cmd === "rename") return rename(rest[0], rest[1], done((i) => `${i.id} is now ${i.name}`));
              if (cmd === "copy") return copy(rest[0], rest[1], done((id) => `copied to ${id}`));
              if (cmd === "remove") return remove(rest[0], done((ok) => (ok ? "removed" : "nothing to remove")));
              if (cmd === "total") return total(rest, done((sum) => `total ${sum}`));
              cb(null, `unknown command ${cmd}`);
            }
        '''),
    },
    solution={
        "store.mjs": d('''
            const items = new Map();
            let active = 0;
            export const stats = { peak: 0 };

            async function later() {
              active++;
              stats.peak = Math.max(stats.peak, active);
              await new Promise((resolve) => setTimeout(resolve, 2));
              active--;
            }

            export async function load(id) {
              await later();
              if (!items.has(id)) throw new Error(`no item ${id}`);
              return { ...items.get(id) };
            }

            export async function save(item) {
              if (!item.id) throw new Error("item needs an id");
              await later();
              items.set(item.id, { ...item });
              return item.id;
            }

            export async function remove(id) {
              await later();
              return items.delete(id);
            }
        '''),
        "service.mjs": d('''
            import { load, save } from "./store.mjs";

            export async function rename(id, name) {
              const item = await load(id);
              item.name = name;
              await save(item);
              return item;
            }

            export async function copy(id, newId) {
              const exists = await load(newId).then(() => true, () => false);
              if (exists) throw new Error(`${newId} exists`);
              return save({ ...(await load(id)), id: newId });
            }

            export async function total(ids) {
              const items = await Promise.all(ids.map((id) => load(id)));
              return items.reduce((sum, item) => sum + item.price, 0);
            }
        '''),
        "cli.mjs": d('''
            import { save, remove } from "./store.mjs";
            import { rename, copy, total } from "./service.mjs";

            async function dispatch([cmd, ...rest]) {
              if (cmd === "add") return `added ${await save({ id: rest[0], name: rest[1], price: Number(rest[2]) })}`;
              if (cmd === "rename") {
                const item = await rename(rest[0], rest[1]);
                return `${item.id} is now ${item.name}`;
              }
              if (cmd === "copy") return `copied to ${await copy(rest[0], rest[1])}`;
              if (cmd === "remove") return (await remove(rest[0])) ? "removed" : "nothing to remove";
              if (cmd === "total") return `total ${await total(rest)}`;
              return `unknown command ${cmd}`;
            }

            export async function run(args) {
              try {
                return await dispatch(args);
              } catch (err) {
                return `error: ${err.message}`;
              }
            }
        '''),
    },
    check=JS_CHECK
    + d('''
        import re
        HEAD = 'setTimeout(() => process.exit(3), 5000).unref(); import * as st from "/task/store.mjs"; import * as sv from "/task/service.mjs"; import { run } from "/task/cli.mjs"; const out = (x) => console.log(JSON.stringify(x)); const err = (p) => p.then(() => "none", (e) => e.message);'
        def js(b): return node(HEAD + b)
        src = {f: open("/task/" + f).read() for f in ("store.mjs", "service.mjs", "cli.mjs")}
        @check("store")
        def _(): return js('const a = await st.save({ id: "a", price: 1 }); const l = await st.load("a"); out([a, l, await st.remove("a"), await st.remove("a")])') == ["a", {"id": "a", "price": 1}, True, False]
        @check("store errors")
        def _(): return js('out([await err(st.load("q")), await err(st.save({}))])') == ["no item q", "item needs an id"]
        @check("service")
        def _(): return js('await st.save({ id: "a", name: "x", price: 2 }); const r = await sv.rename("a", "y"); const c = await sv.copy("a", "b"); out([r.name, c, await sv.total(["a", "b"]), await sv.total([])])') == ["y", "b", 4, 0]
        @check("service errors")
        def _(): return js('await st.save({ id: "a", price: 2 }); out([await err(sv.rename("q", "y")), await err(sv.copy("a", "a")), await err(sv.copy("q", "z")), await err(sv.total(["a", "q"]))])') == ["no item q", "a exists", "no item q", "no item q"]
        @check("total loads at the same time")
        def _(): return js('for (const id of ["a", "b", "c", "d"]) await st.save({ id, price: 1 }); st.stats.peak = 0; await sv.total(["a", "b", "c", "d"]); out(st.stats.peak)') == 4
        @check("cli")
        def _(): return js('const r = []; for (const l of ["add a pen 3", "rename a ink", "copy a b", "total a b", "remove b", "remove b", "copy q z", "add", "what"]) r.push(await run(l.split(" "))); out(r)') == ["added a", "a is now ink", "copied to b", "total 6", "removed", "nothing to remove", "error: no item q", "error: item needs an id", "unknown command what"]
        @check("no callbacks left")
        def _(): return not any(re.search(r"\\bcb\\b|callback|promisify", s) for s in src.values()) and js('out([st.load.length, st.save.length, st.remove.length, sv.rename.length, sv.copy.length, sv.total.length, run.length])') == [1, 1, 1, 2, 2, 1, 1]
    '''),
)

# ── review ──────────────────────────────────────────────────────────────────

REVIEW_PROMPT = d('''
    Review `{file}`. {about}
    It contains several real bugs: code that gives wrong results, loses data or is a security
    hole. Style, naming and missing features do not count, and wrong reports cost points.

    Do not change the file. Write your findings to `findings.json` as a list with one entry per
    bug: [{{"line": 12, "problem": "what goes wrong"}}]. Use the line where the faulty code is.
''')


def planted(text):
    """Split a source with BUG markers into clean text and the marked line numbers."""
    lines = d(text).splitlines()
    bugs = tuple(i for i, line in enumerate(lines, 1) if line.endswith("@BUG"))
    return "\n".join(line.removesuffix("@BUG").rstrip() for line in lines) + "\n", bugs


def review(id, file, about, source):
    text, bugs = planted(source)
    add(
        id=id,
        category="review",
        prompt=REVIEW_PROMPT.format(file=file, about=about),
        files={file: text},
        bugs=bugs,
        solution={"findings.json": json.dumps([{"line": b, "problem": "x"} for b in bugs])},
    )


review(
    "review-python",
    "files.py",
    "It serves each user's own files and keeps an index in SQLite.",
    '''
    """Per-user file storage with a SQLite index."""
    import hashlib
    import hmac
    import os
    import sqlite3
    import tempfile
    from datetime import datetime, timedelta, timezone
    from pathlib import Path

    PAGE = 50


    class Storage:
        def __init__(self, root, database, secret):
            self.root = Path(root).resolve()
            self.secret = secret
            self.db = sqlite3.connect(database)
            self.db.execute(
                "CREATE TABLE IF NOT EXISTS files (owner TEXT, name TEXT, size INTEGER,"
                " created TEXT, PRIMARY KEY (owner, name))"
            )

        def _path(self, owner, name):
            base = (self.root / hashlib.sha256(owner.encode()).hexdigest()).resolve()
            path = (base / name).resolve()
            if not str(path).startswith(str(self.root)):  @BUG
                raise PermissionError(name)
            return path

        def save(self, owner, name, data):
            path = self._path(owner, name)
            path.parent.mkdir(parents=True, exist_ok=True)
            handle, temp = tempfile.mkstemp(dir=path.parent)
            try:
                with os.fdopen(handle, "wb") as out:
                    out.write(data)
                os.replace(temp, path)
            except BaseException:
                os.unlink(temp)
                raise
            now = datetime.now(timezone.utc).isoformat()
            with self.db:
                self.db.execute(
                    "INSERT OR REPLACE INTO files VALUES (?, ?, ?, ?)",
                    (owner, name, len(data), now),
                )

        def read(self, owner, name):
            return self._path(owner, name).read_bytes()

        def search(self, owner, text):
            text = text.replace("\\\\", "\\\\\\\\").replace("%", "\\\\%").replace("_", "\\\\_")
            rows = self.db.execute(
                "SELECT name FROM files WHERE owner = ? AND name LIKE ? ESCAPE '\\\\' ORDER BY name",
                (owner, f"%{text}%"),
            )
            return [name for (name,) in rows]

        def page(self, owner, number):
            """One page of names; the first page is number 1."""
            rows = self.db.execute(
                "SELECT name FROM files WHERE owner = ? ORDER BY name LIMIT ? OFFSET ?",
                (owner, PAGE, number * PAGE),  @BUG
            )
            return [name for (name,) in rows]

        def delete_older_than(self, owner, days):
            """Delete the owner's files that are older than the given number of days."""
            limit = (datetime.now(timezone.utc) - timedelta(days=days)).isoformat()
            rows = self.db.execute(
                "SELECT name FROM files WHERE owner = ? AND created < ?", (owner, limit)
            ).fetchall()
            for (name,) in rows:
                self._path(owner, name).unlink(missing_ok=True)
            with self.db:
                self.db.execute("DELETE FROM files WHERE created < ?", (limit,))  @BUG
            return len(rows)

        def sign(self, owner, name, expires):
            text = f"{owner}\\0{name}\\0{expires}".encode()
            return hmac.new(self.secret, text, hashlib.sha256).hexdigest()

        def open_link(self, owner, name, expires, signature, now):
            """Read a file through a signed link that works until `expires`."""
            if not hmac.compare_digest(self.sign(owner, name, expires), signature):
                raise PermissionError("bad signature")
            if now < expires:  @BUG
                raise PermissionError("link expired")
            return self.read(owner, name)

        def usage(self, owner):
            """Bytes used by the owner, 0 without files."""
            (total,) = self.db.execute(
                "SELECT SUM(size) FROM files WHERE owner = ?", (owner,)
            ).fetchone()
            return total  @BUG
    ''',
)

review(
    "review-shell",
    "deploy.sh",
    "It installs a release on this server: `deploy.sh APP VERSION PORT`, run as root by CI.",
    '''
    #!/usr/bin/env bash
    # Install a release and switch to it. Old releases are kept, the newest five.
    set -euo pipefail

    app=${1:?usage: deploy.sh APP VERSION PORT}
    version=${2:?usage: deploy.sh APP VERSION PORT}
    port=${3:?usage: deploy.sh APP VERSION PORT}
    [[ $port =~ ^[0-9]+$ ]] || { echo "bad port" >&2; exit 2; }
    [[ $app =~ ^[a-z][a-z0-9-]*$ && $version =~ ^[0-9]+(\\.[0-9]+)*$ ]] || { echo "bad name or version" >&2; exit 2; }

    base=/srv/apps/$app
    release=$base/releases/$version
    url=https://releases.example.com/$app/$version.tar.gz

    log() { printf '%s %s\\n' "$(date -Is)" "$*" >&2; }

    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT

    exec 9>"/run/lock/deploy-$app.lock"
    flock -n 9 || { log "another deploy is running"; exit 1; }

    [[ ! -e $release ]] || { log "$version is already installed"; exit 1; }

    log "downloading $url"
    curl -fsSL --retry 3 -o "$work/app.tar.gz" "$url"
    curl -fsSL --retry 3 -o "$work/app.sha256" "$url.sha256"

    expected=$(cut -d' ' -f1 "$work/app.sha256")
    actual=$(sha256sum "$work/app.tar.gz" | cut -d' ' -f1)
    if [[ $expected != "$actual" ]]; then
      log "checksum mismatch"  @BUG
    fi

    mkdir -p "$base/releases" "$work/tree"
    tar -xzf "$work/app.tar.gz" -C "$work/tree" --strip-components=1
    chown -R root:root "$work/tree"
    chmod -R 777 "$work/tree"  @BUG
    touch "$work/tree"
    mv -T "$work/tree" "$release"

    previous=$(readlink "$base/current" || true)
    ln -sfn "$release" "$base/current.new"
    mv -T "$base/current.new" "$base/current"
    systemctl restart "$app.service"

    healthy=no
    for _ in {1..30}; do
      if curl -fsS -m 2 -o /dev/null "http://127.0.0.1:$port/health"; then
        healthy=yes
        break
      fi
      sleep 1
    done

    if [[ $healthy = no ]]; then
      log "unhealthy, going back to ${previous:-nothing}"
      if [[ -n $previous ]]; then
        ln -sfn "$previous" "$base/current.new"
        mv -T "$base/current.new" "$base/current"
        systemctl restart "$app.service"
      fi
      exit 0  @BUG
    fi

    # Keep the newest five releases.
    find "$base/releases" -mindepth 1 -maxdepth 1 -type d -printf '%T@ %p\\n' | sort -n | tail -n +6 | cut -d' ' -f2- |  @BUG
      while IFS= read -r old; do
        [[ $old = "$release" ]] || rm -rf -- "$old"
      done

    log "deployed $app $version"
    ''',
)

# ── lookup ──────────────────────────────────────────────────────────────────


def _locks():
    rng = random.Random(11)

    def rev():
        return "".join(rng.choice("0123456789abcdef") for _ in range(40))

    def node(owner, repo, **inputs):
        n = {"locked": {"lastModified": rng.randrange(1780000000, 1798000000), "narHash": "sha256-" + rev()[:30],
                        "owner": owner, "repo": repo, "rev": rev(), "type": "github"},
             "original": {"owner": owner, "repo": repo, "type": "github"}}
        if inputs:
            n["inputs"] = {k.replace("_", "-"): v for k, v in inputs.items()}
        return n

    nodes = {
        "comin": node("nlewo", "comin", nixpkgs="nixpkgs", treefmt_nix="treefmt-nix"),
        "disko": node("nix-community", "disko", nixpkgs=["nixpkgs"]),
        "flake-parts": node("hercules-ci", "flake-parts", nixpkgs_lib="nixpkgs-lib"),
        "home-manager": node("nix-community", "home-manager", nixpkgs=["nixpkgs"]),
        "nixpkgs": node("NixOS", "nixpkgs"),
        "nixpkgs-lib": node("nix-community", "nixpkgs.lib"),
        "nixpkgs_2": node("NixOS", "nixpkgs"),
        "nixpkgs_3": node("NixOS", "nixpkgs"),
        "site": node("example", "site"),
        "sops-nix": node("Mic92", "sops-nix", nixpkgs="nixpkgs_3"),
        "stylix": node("nix-community", "stylix", nixpkgs=["sops-nix", "nixpkgs"], flake_parts=["flake-parts"]),
        "treefmt-nix": node("numtide", "treefmt-nix", nixpkgs=["comin", "nixpkgs"]),
        "root": {"inputs": {"comin": "comin", "disko": "disko", "flake-parts": "flake-parts", "home-manager": "home-manager",
                            "nixpkgs": "nixpkgs_2", "site": "site", "sops-nix": "sops-nix", "stylix": "stylix"}},
    }
    new = json.loads(json.dumps(nodes))
    for name in ("nixpkgs", "site", "stylix"):
        new[name]["locked"]["rev"] = rev()
        new[name]["locked"]["lastModified"] += 86400 * 9
    new["disko"]["locked"]["lastModified"] += 5  # same rev: not an update
    wrap = lambda n: json.dumps({"nodes": dict(sorted(n.items())), "root": "root", "version": 7}, indent=2) + "\n"
    direct = [v for v in new["root"]["inputs"].values()]
    oldest = min(direct, key=lambda n: new[n]["locked"]["lastModified"])
    return wrap(nodes), wrap(new), {
        "system_nixpkgs_rev": new["nixpkgs_2"]["locked"]["rev"],
        "comin_nixpkgs_rev": new["nixpkgs"]["locked"]["rev"],
        "stylix_nixpkgs_rev": new["nixpkgs_3"]["locked"]["rev"],
        "updated_nodes": ["nixpkgs", "site", "stylix"],
        "system_nixpkgs_updated": False,
        "oldest_direct_input": next(k for k, v in new["root"]["inputs"].items() if v == oldest),
        "direct_input_count": 8,
    }


_old_lock, _new_lock, _lock_answer = _locks()
add(
    id="lookup-lock",
    category="lookup",
    prompt=d('''
        `old/flake.lock` and `new/flake.lock` are a Nix flake's lock file before and after an
        update. Answer these questions about them in `answer.json`, an object with these keys:
        - `system_nixpkgs_rev`: full commit of the nixpkgs the flake itself uses, after the update
        - `comin_nixpkgs_rev`: full commit of the nixpkgs its input comin uses, after the update
        - `stylix_nixpkgs_rev`: full commit of the nixpkgs its input stylix uses, after the update
        - `updated_nodes`: names of all lock nodes whose commit changed, sorted
        - `system_nixpkgs_updated`: whether the flake's own nixpkgs got a new commit (true/false)
        - `oldest_direct_input`: the flake's direct input with the oldest date after the update
        - `direct_input_count`: how many direct inputs the flake has
        Do not change the lock files.
    '''),
    files={"old/flake.lock": _old_lock, "new/flake.lock": _new_lock},
    answer=_lock_answer,
    solution={"answer.json": json.dumps(_lock_answer)},
)


def _fleet():
    rng = random.Random(23)
    groups = {g: {"port": p, "memory": m} for g, p, m in
              [("web", 8080, 1024), ("media", 8096, 4096), ("data", 5432, 2048), ("tools", 9000, 512)]}
    groups["web"]["backup"] = True
    groups["data"]["backup"] = True
    default = {"port": 3000, "memory": 256, "backup": False, "enable": True}
    files = {
        "README.md": d('''
            # Fleet

            Settings are merged in this order, later files win per key:
            1. `defaults.json`
            2. `groups/<group>.json`, for the group named in the host's file
            3. `hosts/<name>.json`
            4. `overrides/*.json` in alphabetical order, for the hosts in their `hosts` list

            A file ending in `.disabled` is ignored. `enable: false` turns a host off.
        '''),
        "defaults.json": json.dumps(default, indent=2) + "\n",
    }
    for g, v in groups.items():
        files[f"groups/{g}.json"] = json.dumps(v, indent=2) + "\n"
    words = ["atlas", "birch", "cedar", "delta", "ember", "flint", "grove", "haven", "indigo", "juniper"]
    hosts = {}
    for w in words:
        for n in range(1, 5):
            h = {"group": rng.choice(list(groups))}
            if rng.random() < 0.5:
                h["port"] = rng.choice([8081, 8082, 9443, 7000, 7001])
            if rng.random() < 0.3:
                h["memory"] = rng.choice([768, 3072, 8192])
            if rng.random() < 0.15:
                h["enable"] = False
            hosts[f"{w}-{n}"] = h
            files[f"hosts/{w}-{n}.json"] = json.dumps(h, indent=2) + "\n"
    hosts["cedar-2"].update(group="web", port=8081)
    files["hosts/cedar-2.json"] = json.dumps(hosts["cedar-2"], indent=2) + "\n"
    over = {
        "10-move.json": {"hosts": ["cedar-2", "flint-3", "grove-1"], "set": {"port": 7100}},
        "20-memory.json": {"hosts": ["cedar-2", "delta-4", "haven-2"], "set": {"memory": 6144}},
        "30-move-back.json": {"hosts": ["cedar-2"], "set": {"port": 7200}},
        "40-test.json.disabled": {"hosts": ["cedar-2", "flint-3"], "set": {"port": 1, "memory": 1}},
        "50-off.json": {"hosts": ["birch-1", "haven-2"], "set": {"enable": False}},
    }
    for f, v in over.items():
        files[f"overrides/{f}"] = json.dumps(v, indent=2) + "\n"
    final = {}
    for name, h in hosts.items():
        s = default | groups[h["group"]] | h
        for f in sorted(over):
            if f.endswith(".json") and name in over[f]["hosts"]:
                s = s | over[f]["set"]
        final[name] = s
    on = {n: s for n, s in final.items() if s["enable"]}
    return files, {
        "cedar_2": {"port": final["cedar-2"]["port"], "memory": final["cedar-2"]["memory"]},
        "flint_3_port": final["flint-3"]["port"],
        "enabled_hosts": len(on),
        "enabled_on_port_8081": sorted(n for n, s in on.items() if s["port"] == 8081),
        "enabled_memory_total": sum(s["memory"] for s in on.values()),
        "enabled_without_backup": sum(not s["backup"] for s in on.values()),
    }


_fleet_files, _fleet_answer = _fleet()
add(
    id="lookup-fleet",
    category="lookup",
    prompt=d('''
        This folder holds the settings of a group of servers; `README.md` explains how they are
        merged. Work out the final settings and write `answer.json`, an object with these keys:
        - `cedar_2`: an object with the final `port` and `memory` of cedar-2
        - `flint_3_port`: the final port of flint-3
        - `enabled_hosts`: how many hosts are on
        - `enabled_on_port_8081`: sorted names of the hosts that are on and use port 8081
        - `enabled_memory_total`: the memory of all hosts that are on, added up
        - `enabled_without_backup`: how many hosts that are on have no backup
        Do not change the other files.
    '''),
    files=_fleet_files,
    answer=_fleet_answer,
    solution={"answer.json": json.dumps(_fleet_answer)},
)

# ── shell ───────────────────────────────────────────────────────────────────

add(
    id="shell-prune",
    category="shell",
    prompt=d('''
        Write a bash script `prune.sh` that deletes old backups: `prune.sh [--dry-run] DIR KEEP`.

        - Backups are files directly in DIR named `NAME-YYYY-MM-DD.tar.gz`. NAME can contain
          spaces, dashes and other odd characters, and can start with a dash.
        - For every NAME, keep the KEEP newest backups by the date in the file name (not the
          file's own time) and delete the rest.
        - Never touch anything else: other names, folders, or files in subfolders.
        - Print the name (without the folder) of every deleted file, one per line.
        - `--dry-run` prints the same lines and deletes nothing.
        - If DIR is not a folder, KEEP is not a whole number of at least 1, or the number of
          arguments is wrong: print a message to stderr, exit with 2 and delete nothing.
        - Exit with 0 otherwise, also when there is nothing to delete.
    '''),
    files={},
    solution={
        "prune.sh": d('''
            #!/usr/bin/env bash
            set -euo pipefail
            shopt -s nullglob dotglob

            fail() { echo "$1" >&2; exit 2; }

            dry=no
            if [[ ${1-} = --dry-run ]]; then dry=yes; shift; fi
            (( $# == 2 )) || fail "usage: prune.sh [--dry-run] DIR KEEP"
            [[ -d $1 ]] || fail "not a folder: $1"
            [[ $2 =~ ^0*[1-9][0-9]*$ ]] || fail "KEEP must be a whole number of at least 1"
            dir=$1 keep=$((10#$2))

            declare -A seen
            files=("$dir"/*-[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9].tar.gz)
            while IFS= read -r -d "" line; do
              file=${line#*/}
              [[ -f $dir/$file && ! -L $dir/$file ]] || continue
              name=x${file%-????-??-??.tar.gz}
              seen[$name]=$(( ${seen[$name]-0} + 1 ))
              if (( ${seen[$name]} > keep )); then
                printf '%s\\n' "$file"
                [[ $dry = yes ]] || rm -f -- "$dir/$file"
              fi
            done < <(for f in "${files[@]}"; do f=${f##*/}; printf '%s/%s\\0' "${f: -17:10}" "$f"; done | sort -rz)
        ''')
    },
    check=d('''
        import tempfile
        from pathlib import Path
        def run(files, *args, dirs=(), keep="2"):
            t = Path(tempfile.mkdtemp()); box = t / "my backups"; box.mkdir()
            for i, f in enumerate(files):
                p = box / f; p.parent.mkdir(exist_ok=True); p.write_text("x"); os.utime(p, (10**9 - i, 10**9 - i))
            for x in dirs: (box / x).mkdir()
            p = subprocess.run(["bash", "/task/prune.sh", *args, str(box), keep], capture_output=True, text=True, timeout=20, cwd=t)
            return p, sorted(str(f.relative_to(box)) for f in box.rglob("*") if f.is_file()), sorted(p.stdout.splitlines())
        def n(name, *days): return [f"{name}-{x}.tar.gz" for x in days]
        A = n("db", "2026-01-01", "2026-01-02", "2025-12-31", "2026-02-01")
        @check("must keep the newest by date")
        def _():
            p, left, out = run(A); return p.returncode == 0 and left == sorted([A[1], A[3]]) and out == sorted([A[0], A[2]])
        @check("names are separate")
        def _():
            b = n("db-old", "2026-01-01", "2026-01-02"); p, left, _ = run(A + b); return left == sorted([A[1], A[3]] + b)
        @check("odd names")
        def _():
            f = [x for name in ("my site", "-rf", "a*b", "$(x)") for x in n(name, "2026-01-01", "2026-01-02", "2026-01-03")]
            p, left, out = run(f); return p.returncode == 0 and out == sorted(x for x in f if "01-01" in x) and len(left) == 8
        @check("dry run")
        def _():
            p, left, out = run(A, "--dry-run"); return left == sorted(A) and out == sorted([A[0], A[2]])
        @check("leaves other files alone")
        def _():
            o = ["notes.txt", "db-2026-1-1.tar.gz", "db-2020-01-01.tar.gz.part", "sub/db-2019-01-01.tar.gz", "db-2018-01-01.zip"]
            p, left, _ = run(A + o, dirs=n("db", "2017-01-01")); return p.returncode == 0 and set(o) <= set(left) and len(left) == 7
        @check("nothing to delete")
        def _():
            p, left, out = run([]); q = run(A, keep="9"); return p.returncode == 0 and out == [] and q[0].returncode == 0 and len(q[1]) == 4
        @check("bad KEEP")
        def _(): return all(run(A, keep=k)[0].returncode == 2 and len(run(A, keep=k)[1]) == 4 for k in ("0", "-1", "x", "1.5", ""))
        @check("bad arguments")
        def _():
            r = lambda *a: subprocess.run(["bash", "/task/prune.sh", *a], capture_output=True, text=True, timeout=20)
            return all(p.returncode == 2 and p.stderr for p in (r(), r("/tmp"), r("/nope", "2"), r("/tmp", "2", "3")))
    '''),
)


def _log():
    rng = random.Random(5)
    services = ["auth", "files", "photos", "search", "wiki"]
    rows, t = [], 1798000000
    for i in range(6000):
        t += rng.randrange(0, 4)
        ip = f"10.{rng.randrange(3)}.{rng.randrange(6)}.{rng.randrange(1, 60)}"
        svc = rng.choice(services)
        status = rng.choices([200, 204, 301, 404, 500, 502, 503], [70, 5, 5, 10, 3, 4, 3])[0]
        ms = max(1, int(rng.lognormvariate(4, 0.9)))
        path = rng.choice(["/", "/api/items", "/api/items?status=500", "/login", "/health"])
        rows.append((t, ip, svc, status, ms, path))
    import datetime as dt

    def stamp(s):
        return dt.datetime.fromtimestamp(s, dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    text = "".join(f'{stamp(a)} {b} {c} "GET {p}" {s} {m}ms\n' for a, b, c, s, m, p in rows)
    real = [r for r in rows if r[5] != "/health"]
    errors = [r for r in real if r[3] >= 500]
    per = {s: sum(r[2] == s for r in errors) for s in services}
    photos = sorted(r[4] for r in real if r[2] == "photos")
    minute = {}
    for r in errors:
        minute[stamp(r[0])[:16]] = minute.get(stamp(r[0])[:16], 0) + 1
    top = max(minute.values())
    return text, {
        "requests": len(real),
        "errors_per_service": per,
        "photos_p95_ms": photos[-(-len(photos) * 95 // 100) - 1],
        "unique_clients": len({r[1] for r in real}),
        "worst_minute": min(k for k, v in minute.items() if v == top),
        "slowest_ms": max(r[4] for r in real),
    }


_log_text, _log_answer = _log()
add(
    id="shell-log",
    category="shell",
    prompt=d('''
        `access.log` has one request per line: time, client, service, request, status, duration.
        Leave out all requests to `/health`, then write `answer.json`, an object with these keys:
        - `requests`: number of requests
        - `errors_per_service`: an object with the number of 5xx answers for every service
        - `photos_p95_ms`: the 95th percentile of the duration for the service photos, as a whole
          number, with the nearest-rank method (the value at position ceil(0.95 * n) when sorted)
        - `unique_clients`: number of different client addresses
        - `worst_minute`: the minute with the most 5xx answers as `YYYY-MM-DDTHH:MM`; the earliest
          one if there are several
        - `slowest_ms`: the longest duration, as a whole number
        Do not change the log.
    '''),
    files={"access.log": _log_text},
    answer=_log_answer,
    solution={"answer.json": json.dumps(_log_answer)},
)
