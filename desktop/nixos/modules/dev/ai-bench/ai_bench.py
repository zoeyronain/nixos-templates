"""Compare Claude Code, Codex, Antigravity and the local model on small tasks, and pick the best one.

ai-bench run      run the tasks (uses your plans' limits)
ai-bench report   show the scores
ai-bench check    test the grading itself; uses no plan
ai                open the best tool for a job
"""

import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import shutil
import signal
import statistics
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from pathlib import Path

from tasks import CATEGORIES, FINISH, PRELUDE, TASKS

HOME = Path.home()
STATE = Path(os.environ.get("XDG_STATE_HOME") or HOME / ".local/state") / "ai-bench"
RESULTS = STATE / "results.jsonl"
CHOICES = STATE / "choices.json"
LOCAL_LLM = "http://127.0.0.1:8090"
LOCAL_MODEL = "qwen4-35b-a3b"
CLOSE = 5  # scores this close count as equal; speed decides then
TOOLS = {"claude": "Claude Code", "codex": "Codex", "agy": "Antigravity", "opencode": "OpenCode"}
# What a bare tool name means. agy has the effort in the model's name.
DEFAULTS = {"claude": "claude-opus-5-6@medium", "codex": "gpt-6.3-astra@medium", "agy": "gemini-4-carbon-medium",
            "opencode": f"local/{LOCAL_MODEL}"}
SUFFIX = "\n\nWork only in the current folder. Finish the task completely without asking questions."


def say(text=""):
    print(text, flush=True)


# ── tools ───────────────────────────────────────────────────────────────────


def full(contestant):
    """TOOL[:MODEL[@EFFORT]] with the default model filled in."""
    tool, _, model = contestant.partition(":")
    if tool not in TOOLS:
        sys.exit(f"unknown tool {tool!r}; use one of: {', '.join(TOOLS)}")
    return f"{tool}:{model or DEFAULTS[tool]}"


def split(contestant):
    """(tool, model with effort, the options that select them)"""
    tool, _, name = full(contestant).partition(":")
    model, _, effort = name.partition("@")
    return tool, name, ["--model", model, *(["--effort", effort] if effort else [])]


def batch_command(contestant, prompt):
    """The command for one task. Permission prompts are off because bubblewrap is the fence."""
    tool, _, pick = split(contestant)
    if tool == "claude":
        return ["claude", "-p", "--safe-mode", "--no-session-persistence", "--output-format", "json",
                "--dangerously-skip-permissions", *pick, prompt]
    if tool == "codex":
        return ["codex", "exec", "--json", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check",
                "--dangerously-bypass-approvals-and-sandbox", *pick, prompt]
    if tool == "opencode":
        # --standalone: the shared OpenCode server would do the work outside the sandbox.
        return ["opencode", "run", "--standalone", "--auto", "--format", "json", *pick, prompt]
    # --no-server: a shared agy server would do the work outside the sandbox.
    return ["agy", "--no-server", "--output-format", "json", "--dangerously-skip-permissions", *pick, "-p", prompt]


def open_command(contestant, prompt, once):
    """The normal command, with the tool's own settings and permission prompts."""
    tool, _, pick = split(contestant)
    if tool == "codex":
        if "--effort" in pick and not once:  # only `codex exec` has --effort
            pick = [*pick[:2], "--config", f"model_reasoning_effort={pick[3]}"]
        return ["codex", *(["exec"] if once else []), *pick, *([prompt] if prompt else [])]
    if tool == "opencode":
        return [tool, *(["run", *pick, prompt] if once else [*pick, *(["--prompt", prompt] if prompt else [])])]
    if not prompt:
        return [tool, *pick]
    flag = ["-p"] if once else {"claude": [], "agy": ["-i"]}[tool]
    return [tool, *pick, *flag, prompt]


# ── sandbox ─────────────────────────────────────────────────────────────────


def sandbox(task_dir, command, tool=None, check_dir=None):
    """Run in bubblewrap: an empty home, the task folder, and only this tool's own login."""
    args = ["bwrap", "--die-with-parent", "--unshare-pid", "--unshare-ipc", "--unshare-uts", "--new-session",
            "--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp", "--ro-bind", "/nix", "/nix",
            # No Nix daemon: a trusted user could do far more through it than the sandbox allows.
            "--tmpfs", "/nix/var", "--ro-bind", "/etc", "/etc", "--tmpfs", "/run",
            "--ro-bind", "/run/current-system", "/run/current-system", "--ro-bind-try", "/bin", "/bin",
            "--ro-bind-try", "/usr", "/usr", "--tmpfs", str(HOME), "--bind", str(task_dir), "/task", "--chdir", "/task",
            "--clearenv"]
    env = {k: os.environ[k] for k in ("PATH", "LANG", "LOCALE_ARCHIVE", "SSL_CERT_FILE", "NIX_SSL_CERT_FILE", "AI_BENCH_NIXLIB")
           if k in os.environ}
    env |= {"HOME": str(HOME), "USER": os.environ.get("USER", "user"), "TERM": "dumb", "NIX_REMOTE": "dummy://", "NO_COLOR": "1"}
    if check_dir:
        args += ["--ro-bind", str(check_dir), "/check", "--unshare-net"]
    if tool:
        args += ["--ro-bind-try", "/run/systemd/resolve", "/run/systemd/resolve", "--ro-bind-try", "/run/nscd", "/run/nscd"]
        homes = {"claude": [".claude", ".claude.json"], "codex": [".codex"], "agy": [".gemini"], "opencode": []}[tool]
        for name in homes:
            args += ["--bind-try", str(HOME / name), str(HOME / name)]
        if tool == "claude":
            for name in ("settings.json", "settings.local.json", "CLAUDE.md", "projects", "plugins", "hooks", "skills"):
                args += ["--ro-bind-try", str(HOME / ".claude" / name), str(HOME / ".claude" / name)]
        if tool == "opencode":  # only the list of models; its logins stay outside
            config = str(HOME / ".config/opencode/opencode.json")
            args += ["--ro-bind-try", config, config]
        if tool == "codex":
            args += ["--ro-bind-try", str(HOME / ".codex/config.toml"), str(HOME / ".codex/config.toml")]
    for key, value in env.items():
        args += ["--setenv", key, value]
    return args, command


class KeyringProxy:
    """agy keeps its login in the keyring; let it reach that and nothing else on D-Bus."""

    def __init__(self, tool):
        self.process = None
        bus = os.environ.get("DBUS_SESSION_BUS_ADDRESS", f"unix:path=/run/user/{os.getuid()}/bus")
        self.dir = Path(tempfile.mkdtemp(prefix="ai-bench-bus-"))
        self.args = []
        if tool != "agy" or not shutil.which("xdg-dbus-proxy"):
            return
        sock = self.dir / "bus"
        self.process = subprocess.Popen(["xdg-dbus-proxy", bus, str(sock), "--filter", "--talk=org.freedesktop.secrets"])
        for _ in range(50):
            if sock.exists():
                break
            time.sleep(0.1)
        self.args = ["--bind", str(self.dir), "/run/bus", "--setenv", "DBUS_SESSION_BUS_ADDRESS", "unix:path=/run/bus/bus"]

    def __enter__(self):
        return self.args

    def __exit__(self, *_):
        if self.process:
            self.process.terminate()
            self.process.wait()
        shutil.rmtree(self.dir, ignore_errors=True)


def execute(args, timeout):
    """Run and return (exit code or None on timeout, stdout, stderr)."""
    p = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                         errors="replace", start_new_session=True)
    RUNNING.add(p)
    try:
        out, err = p.communicate(timeout=timeout)
        return p.returncode, out, err
    except subprocess.TimeoutExpired:
        os.killpg(p.pid, signal.SIGKILL)
        out, err = p.communicate()
        return None, out, err
    finally:
        RUNNING.discard(p)


RUNNING = set()

# ── grading ─────────────────────────────────────────────────────────────────


def write(folder, files):
    for name, text in files.items():
        path = folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)


def load_json(path):
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return None


def same(a, b):
    return type(a) is type(b) and a == b


def grade(task, folder):
    """Return (score 0-100, list of what went wrong)."""
    if task.bugs:
        found = load_json(folder / "findings.json")
        if not isinstance(found, list):
            return 0, ["no readable findings.json"]
        lines = [f.get("line") for f in found if isinstance(f, dict)]
        lines = [n for n in lines if isinstance(n, int)]
        # Nearby lines count: a bug in a call can be reported at its first or last line.
        hits = {b for b in task.bugs if any(abs(n - b) <= 2 for n in lines)}
        wrong = [n for n in lines if not any(abs(n - b) <= 2 for b in task.bugs)]
        total = 2 * len(hits) + len(wrong) + len(task.bugs) - len(hits)
        notes = [f"missed line {b}" for b in sorted(set(task.bugs) - hits)] + [f"wrong report at line {n}" for n in wrong]
        return round(200 * len(hits) / total), notes
    if task.answer:
        got = load_json(folder / "answer.json")
        if not isinstance(got, dict):
            return 0, ["no readable answer.json"]
        bad = [k for k, v in task.answer.items() if not same(got.get(k), v)]
        return round(100 * (len(task.answer) - len(bad)) / len(task.answer)), bad
    with tempfile.TemporaryDirectory(prefix="ai-bench-check-") as check_dir:
        Path(check_dir, "check.py").write_text(PRELUDE + task.check + FINISH)
        args, command = sandbox(folder, ["python3", "/check/check.py"], check_dir=check_dir)
        code, out, err = execute(args + command, 120)
    try:
        results = json.loads(out.strip().splitlines()[-1])
    except (IndexError, ValueError):
        last = (err.strip().splitlines() or ["the check gave no result"])[-1]
        return 0, ["timed out" if code is None else last[:200]]
    bad = [name for name, ok in results.items() if not ok]
    if any(name.startswith("must") for name in bad):
        return 0, bad
    return round(100 * (len(results) - len(bad)) / len(results)), bad


def suite_id(task):
    parts = [task.prompt, task.check, json.dumps([task.files, task.answer, task.bugs], sort_keys=True)]
    return hashlib.sha256("\0".join(parts).encode()).hexdigest()[:12]


# ── running ─────────────────────────────────────────────────────────────────


def problem(code, out, err):
    """A tool failure (limit, login, network) is not a wrong answer: say what it was, or None."""
    data = None
    try:
        data = json.loads(out)
    except ValueError:
        pass
    if isinstance(data, dict) and (data.get("is_error") or data.get("error")):
        return str(data.get("result") or data.get("error"))[:300]
    if code == 0:
        return None
    for line in reversed(out.strip().splitlines()):
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if isinstance(event, dict) and event.get("type") in ("error", "turn.failed"):
            return json.dumps(event.get("error") or event.get("message"))[:300]
    lines = (err.strip() or out.strip()).splitlines()
    return (lines[-1] if lines else f"exit code {code}")[:300]


def models_used(out):
    try:
        data = json.loads(out)
        return sorted(data["modelUsage"])
    except (ValueError, KeyError, TypeError):
        return []


def run_one(contestant, task, timeout, keep):
    tool = split(contestant)[0]
    folder = Path(tempfile.mkdtemp(prefix=f"ai-bench-{tool}-{task.id}-"))
    try:
        write(folder, task.files)
        with KeyringProxy(tool) as bus:
            args, command = sandbox(folder, batch_command(contestant, task.prompt + SUFFIX), tool=tool)
            start = time.monotonic()
            code, out, err = execute(args + bus + command, timeout)
            seconds = round(time.monotonic() - start)
        result = {"contestant": contestant, "task": task.id, "suite": suite_id(task), "seconds": seconds,
                  "time": int(time.time()), "models": models_used(out)}
        failed = None if code is None else problem(code, out, err)
        # Thinking past the answer limit is the model's own doing, like running out of time.
        endless = bool(failed) and "output-limit" in failed
        if failed and not endless:
            return result | {"error": failed}
        # The questions must not be answered by changing the files they are about.
        changed = [n for n, t in task.files.items() if (task.answer or task.bugs) and
                   (not (folder / n).is_file() or (folder / n).read_text(errors="replace") != t)]
        score, notes = (0, ["changed " + changed[0]]) if changed else grade(task, folder)
        if code is None:
            notes = ["ran out of time", *notes]
        if endless:
            notes = ["answer got too long", *notes]
        return result | {"score": score, "notes": notes}
    finally:
        if keep:
            say(f"  kept {folder}")
        else:
            shutil.rmtree(folder, ignore_errors=True)


def read_results():
    """All results that belong to the current version of their task."""
    current = {t.id: suite_id(t) for t in TASKS}
    found = []
    if RESULTS.exists():
        for line in RESULTS.read_text().splitlines():
            try:
                r = json.loads(line)
            except ValueError:
                continue
            if "score" in r and ":" in r["contestant"] and current.get(r["task"]) == r["suite"]:
                found.append(r)
    return found


LOCK = threading.Lock()


def is_local(contestant):
    return split(contestant)[1].startswith("local/")


def local_up():
    """The local models only run in the normal Hyprland session."""
    try:
        with urllib.request.urlopen(f"{LOCAL_LLM}/health", timeout=5) as answer:
            return answer.status == 200
    except OSError:
        return False


def run_group(group, plan, args):
    for c in group:
        run_contestant(c, plan[c], args)


def run_contestant(contestant, tasks, args):
    errors = 0
    for task in tasks:
        if STOP.is_set():
            return
        with LOCK:
            say(f"  {split(contestant)[1]:<24} {task.id:<16} started {time.strftime('%H:%M')}")
        r = run_one(contestant, task, args.timeout * 60, args.keep)
        if STOP.is_set():
            return
        with LOCK:
            with RESULTS.open("a") as f:
                f.write(json.dumps(r) + "\n")
            if "error" in r:
                say(f"  {split(contestant)[1]:<24} {task.id:<16} could not run: {r['error']}")
            else:
                notes = f"  ({'; '.join(r['notes'][:3])})" if r["notes"] else ""
                say(f"  {split(contestant)[1]:<24} {task.id:<16} {r['score']:>3}  {r['seconds']:>4}s{notes}")
        errors = errors + 1 if "error" in r else 0
        if errors == 2:
            # Likely a limit or a login problem: more attempts would only make it worse.
            say(f"  {contestant}: stopped after two failures in a row; run the same command later to continue")
            return


STOP = threading.Event()


def choose_tasks(args):
    names = {t.id for t in TASKS} | set(CATEGORIES)
    for t in args.task:
        if t not in names:
            sys.exit(f"unknown task or category {t!r}; see: ai-bench list")
    tasks = [t for t in TASKS if not args.task or t.id in args.task or t.category in args.task]
    if args.quick:
        first = {}
        for t in tasks:
            first.setdefault(t.category, t)
        tasks = list(first.values())
    return tasks


def cmd_run(args):
    contestants = list(dict.fromkeys(map(full, args.use or TOOLS)))
    for c in contestants:
        if not shutil.which(split(c)[0]):
            sys.exit(f"{split(c)[0]} is not installed")
    if any(map(is_local, contestants)) and not local_up():
        if args.use:
            sys.exit("the local model is not running: systemctl --user start llama")
        say("The local model is not running, so it is left out.")
        contestants = [c for c in contestants if not is_local(c)]
    tasks = choose_tasks(args)
    done = {(r["contestant"], r["task"]) for r in read_results()} if not args.again else set()
    plan = {c: [t for t in tasks if (c, t.id) not in done] for c in contestants}
    count = sum(map(len, plan.values()))
    if not count:
        say("Everything has a result already. Use --again to run it once more.\n")
        return cmd_report(args)
    STATE.mkdir(parents=True, exist_ok=True)
    say(f"{count} runs: " + ", ".join(f"{split(c)[1]} {len(t)}" for c, t in plan.items()) + ". All but the local model count towards your plans' limits.")
    say(f"A task can take up to {args.timeout} minutes. Ctrl+C stops; the same command continues later.")
    if not args.yes:
        if not sys.stdin.isatty():
            sys.exit("add --yes to run without this question")
        if input("Start? [y/N] ").strip().lower() not in ("y", "yes"):
            return None
    # The tools run side by side; each does one task at a time. Local models take turns: the
    # graphics card fits one.
    todo = [c for c in contestants if plan[c]]
    groups = [[c] for c in todo if not is_local(c)] + [[c for c in todo if is_local(c)]]
    with concurrent.futures.ThreadPoolExecutor(len(groups)) as pool:
        jobs = [pool.submit(run_group, g, plan, args) for g in groups if g]
        try:
            for job in concurrent.futures.as_completed(jobs):
                job.result()
        except KeyboardInterrupt:
            STOP.set()
            for p in list(RUNNING):
                os.killpg(p.pid, signal.SIGKILL)
            say("\nStopped. Finished results are saved.")
    say()
    return cmd_report(args)


# ── choosing ────────────────────────────────────────────────────────────────


def table():
    """{category: {contestant: (score, seconds, number of results, {task: (score, seconds)})}}"""
    category = {t.id: t.category for t in TASKS}
    groups = {}
    for r in read_results():
        groups.setdefault(category[r["task"]], {}).setdefault(r["contestant"], {}).setdefault(r["task"], []).append(r)
    data = {}
    for cat, cs in groups.items():
        for c, by_task in cs.items():
            tasks = {t: (statistics.mean(r["score"] for r in rs), statistics.mean(r["seconds"] for r in rs)) for t, rs in by_task.items()}
            data.setdefault(cat, {})[c] = (*average(tasks.values()), sum(map(len, by_task.values())), tasks)
    return data


def average(pairs):
    scores, seconds = zip(*pairs)
    return round(statistics.mean(scores)), round(statistics.mean(seconds))


def winner(scores):
    """(contestant, reason). Compared on the tasks they all did, so an extra task is no advantage."""
    if not scores:
        return None, "no results"
    shared = set.intersection(*(set(s[3]) for s in scores.values()))
    if not shared:  # nothing in common: only those with the most tasks compete
        most = max(len(s[3]) for s in scores.values())
        scores = {c: s for c, s in scores.items() if len(s[3]) == most}
    full = {c: average([v for t, v in s[3].items() if t in shared or not shared]) for c, s in scores.items()}
    best = max(s[0] for s in full.values())
    close = {c: s for c, s in full.items() if s[0] >= best - CLOSE}
    pick = min(close, key=lambda c: (close[c][1], -close[c][0], c))
    if len(full) == 1:
        return pick, "the only one tested"
    return pick, "best score" if len(close) == 1 else f"equal score for {len(close)}, this one was fastest"


def choices():
    return load_json(CHOICES) or {}


def cmd_report(args):
    data, own = table(), choices()
    if not data and not own:
        say("No results yet. Start with: ai-bench run --quick")
        return
    contestants = sorted({c for cs in data.values() for c in cs})
    names = {c: split(c)[1] for c in contestants}
    width = max([len(n) for n in names.values()] + [11]) + 2
    say(f"{'':<10}" + "".join(f"{names[c]:<{width}}" for c in contestants) + "use")
    for cat in CATEGORIES:
        cs = data.get(cat, {})
        pick, why = winner(cs)
        if cat in own:
            pick, why = own[cat], "your choice"
        cells = "".join(f"{(f'{cs[c][0]:>3}  {cs[c][1]:>3}s' if c in cs else '  -'):<{width}}" for c in contestants)
        say(f"{cat:<10}{cells}{split(pick)[0] if pick else '-'} ({why})")
    fewest = min((s[2] for cs in data.values() for s in cs.values()), default=0)
    say("\nScore out of 100, then the average time per task.")
    if fewest < 4:
        say("Few runs so far: small differences are luck. `ai-bench run --again` adds another round.")
    missed = {}
    for r in read_results():
        for note in r["notes"]:
            missed.setdefault((r["contestant"], r["task"]), []).append(note)
    if missed and getattr(args, "details", False):
        say("\nWhat went wrong:")
        for (c, t), notes in sorted(missed.items()):
            say(f"  {c} {t}: {'; '.join(dict.fromkeys(notes))}")


def cmd_list(_):
    for cat, text in CATEGORIES.items():
        say(f"{cat:<10}{text}")
        say("          tasks: " + ", ".join(t.id for t in TASKS if t.category == cat))


def cmd_prefer(args):
    own = choices()
    if args.contestant == "auto":
        own.pop(args.category, None)
    else:
        split(args.contestant)
        own[args.category] = args.contestant
    STATE.mkdir(parents=True, exist_ok=True)
    CHOICES.write_text(json.dumps(own, indent=2) + "\n")
    say(f"{args.category}: {own.get(args.category, 'the benchmark decides')}")


def cmd_check(_):
    """Every reference solution must score 100 and every untouched task less than 60."""
    def one(task):
        scores = []
        for files in (task.files, task.files | task.solution):
            with tempfile.TemporaryDirectory(prefix="ai-bench-") as folder:
                write(Path(folder), files)
                scores.append(grade(task, Path(folder)))
        return task, *scores

    bad = 0
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        for task, before, after in pool.map(one, TASKS):
            ok = after[0] == 100 and before[0] < 60
            bad += not ok
            say(f"{'ok ' if ok else 'BAD'} {task.id:<16} untouched {before[0]:>3}, solved {after[0]:>3}" + ("" if ok else f"  {before[1]} {after[1]}"))
    if bad:
        sys.exit(f"{bad} tasks are graded wrongly")


# ── ai ──────────────────────────────────────────────────────────────────────


def ask_local(prompt):
    """Let the language model on this computer name the category; None if it can't."""
    listing = "\n".join(f"{k}: {v}" for k, v in CATEGORIES.items())
    body = {
        "model": LOCAL_MODEL,
        "messages": [{"role": "user", "content": f"Pick the category that fits the request best.\n{listing}\n\n"
                      f"Request: {prompt[:2000]}\n\nAnswer with the category name only."}],
        "max_tokens": 10, "temperature": 0, "chat_template_kwargs": {"enable_thinking": False},
    }
    request = urllib.request.Request(f"{LOCAL_LLM}/v1/chat/completions", json.dumps(body).encode(), {"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=20) as answer:
            text = json.load(answer)["choices"][0]["message"]["content"].lower()
    except (OSError, ValueError, KeyError, IndexError, AttributeError):
        return None
    words = [w for w in re.findall(r"[a-z]+", text) if w in CATEGORIES]
    return words[0] if words else None


def menu():
    names = list(CATEGORIES)
    for i, name in enumerate(names, 1):
        say(f"{i}  {name:<10}{CATEGORIES[name]}")
    try:
        answer = input("What kind of job is it? ").strip().lower()
    except (EOFError, KeyboardInterrupt):
        sys.exit("\nnothing chosen")
    if answer.isdigit() and 1 <= int(answer) <= len(names):
        return names[int(answer) - 1]
    return answer if answer in CATEGORIES else sys.exit("nothing chosen")


def main_ai():
    parser = argparse.ArgumentParser(
        prog="ai", description="Open the tool that did best for this kind of job, in the current folder.",
        epilog="Kinds: " + ", ".join(CATEGORIES) + ". Without one, the local language model decides, or a menu asks.")
    parser.add_argument("-p", "--print", action="store_true", dest="once", help="answer once instead of opening the tool")
    parser.add_argument("-n", "--dry-run", action="store_true", help="only show which tool it would be")
    parser.add_argument("-u", "--use", metavar="TOOL[:MODEL[@EFFORT]]", help="use this tool instead")
    parser.add_argument("words", nargs="*", metavar="[KIND] PROMPT")
    args = parser.parse_args()
    words = args.words
    category = words[0] if words and words[0] in CATEGORIES else None
    if category and len(words) <= 2:
        words = words[1:]  # ai review "the prompt"; in `ai review this diff` the word is part of it
    prompt = " ".join(words)
    if args.once and not prompt:
        parser.error("-p needs a prompt")
    if args.use:
        pick, why = args.use, "you asked for it"
        split(pick)
    else:
        if not category:
            category = (prompt and ask_local(prompt)) or (menu() if sys.stdin.isatty() else sys.exit("name a kind: " + ", ".join(CATEGORIES)))
        own = choices().get(category)
        scores = table().get(category, {})
        if any(map(is_local, scores)) and not local_up():
            scores = {c: s for c, s in scores.items() if not is_local(c)}
        pick, why = (own, "your choice") if own else winner(scores)
        if not pick:
            sys.exit(f"No results for {category} yet. Run: ai-bench run {category}\nOr pick one: ai-bench prefer {category} claude")
    print(f"{category + ' → ' if category else ''}{TOOLS[split(pick)[0]]} {split(pick)[1]} ({why})", file=sys.stderr, flush=True)
    if args.dry_run:
        return
    command = open_command(pick, prompt, args.once)
    try:
        os.execvp(command[0], command)
    except FileNotFoundError:
        sys.exit(f"{command[0]} is not installed")


def main():
    parser = argparse.ArgumentParser(prog="ai-bench", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(required=True, metavar="COMMAND")
    run = sub.add_parser("run", help="run the tasks that have no result yet")
    run.add_argument("task", nargs="*", help="task or category names (default: all)")
    run.add_argument("-u", "--use", action="append", metavar="TOOL[:MODEL[@EFFORT]]", help="claude, codex, agy or opencode (the local model), with a model if you like; repeatable")
    run.add_argument("-q", "--quick", action="store_true", help="one task per category")
    run.add_argument("-a", "--again", action="store_true", help="also repeat tasks that have a result")
    run.add_argument("-y", "--yes", action="store_true", help="start without asking")
    run.add_argument("-t", "--timeout", type=int, default=10, metavar="MIN", help="minutes per task (default 10)")
    run.add_argument("-k", "--keep", action="store_true", help="keep the work folders to look at")
    run.set_defaults(fn=cmd_run)
    report = sub.add_parser("report", help="show the scores")
    report.add_argument("-d", "--details", action="store_true", help="also show what went wrong")
    report.set_defaults(fn=cmd_report)
    sub.add_parser("list", help="show the categories and tasks").set_defaults(fn=cmd_list)
    sub.add_parser("check", help="test the grading, without using any plan").set_defaults(fn=cmd_check)
    prefer = sub.add_parser("prefer", help="always use one tool for a category")
    prefer.add_argument("category", choices=CATEGORIES)
    prefer.add_argument("contestant", metavar="TOOL[:MODEL[@EFFORT]]|auto")
    prefer.set_defaults(fn=cmd_prefer)
    args = parser.parse_args()
    args.fn(args)


if __name__ == "__main__":
    main()
