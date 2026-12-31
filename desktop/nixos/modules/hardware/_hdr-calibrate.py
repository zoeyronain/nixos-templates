"""Find a monitor's HDR limits by eye, like the Windows HDR Calibration app.

Four screens, each a series of pictures with a known brightness. Left/Right change the
level, Enter takes it, Esc stops. Prints the values for the monitor in Hyprland's Lua config.
"""
import json, os, subprocess, sys, tempfile

W, H = 860, 360  # scaled up without smoothing
STEPS = [
    ("peak", "Highlights: raise it until the inner square just disappears",
     "max_luminance", [300, 350, 400, 425, 450, 475, 500, 525, 550, 575, 600, 650, 700, 800, 900,
                       1000, 1100, 1200, 1300, 1400, 1500, 1700, 2000]),
    ("full", "Whole screen: raise it until the inner square just disappears",
     "max_avg_luminance", [100, 125, 150, 175, 200, 225, 250, 275, 300, 325, 350, 375, 400, 450,
                           500, 600, 700, 800, 1000]),
    ("black", "Black (dark room): lower it until the square just disappears",
     "min_luminance", [0, 0.0005, 0.001, 0.002, 0.003, 0.005, 0.0075, 0.01, 0.015, 0.02, 0.03,
                       0.05, 0.075, 0.1, 0.15, 0.2, 0.3, 0.4, 0.5]),
    ("white", "White of normal apps: pick what is comfortable to read",
     "sdr_max_luminance", [80, 100, 120, 140, 160, 180, 203, 225, 250, 275, 300, 350, 400]),
]
START = {"peak": 300, "full": 100, "black": 0.1, "white": 203}


def pq(nits):
    """10-bit code of a brightness in the HDR10 (ST 2084) curve."""
    y = (nits / 10000) ** 0.1593017578125
    return round(1023 * ((0.8359375 + 18.8515625 * y) / (1 + 18.6875 * y)) ** 78.84375)


def rect(share):
    """A centred box with this share of the screen, in the screen's shape."""
    w, h = round(W * share**0.5 / 2), round(H * share**0.5 / 2)
    return W // 2 - w, H // 2 - h, W // 2 + w, H // 2 + h


def picture(kind, nits):
    boxes = {  # background, then boxes on top of it
        "peak": (0, [(rect(0.02), 10000), (rect(0.005), nits)]),
        "full": (10000, [(rect(0.02), nits)]),
        "black": (0, [(rect(0.04), nits)]),
        "white": (0, [(rect(0.25), nits)]),
    }
    base, over = boxes[kind]
    code = lambda n: pq(n).to_bytes(2, "little") if n else b"\0\0"
    rows = []
    for y in range(H):
        row = bytearray(code(base) * W)
        for (x0, y0, x1, y1), n in over:
            if y0 <= y < y1:
                row[2 * x0:2 * x1] = code(n) * (x1 - x0)
        rows.append(bytes(row))
    return b"".join(rows) * 3  # G, B and R planes


LUA = """
local steps, out = %s, os.getenv("HDR_OUT")
local s, i, overlay = 1, 1
local function show()
  local st = steps[s]
  mp.commandv("seek", st.first + i - 1, "absolute", "exact")
  overlay = overlay or mp.create_osd_overlay("ass-events")
  overlay.data = "{\\\\an2\\\\fs26\\\\bord0\\\\1c&H707070&}" .. s .. "/" .. #steps .. "  " .. st.text ..
    "\\\\N" .. st.levels[i] .. " nits   (Left/Right, Enter = take it, Esc = stop)"
  overlay:update()
end
local function start(n)
  s = n; i = steps[s].start; show()
end
local function move(d)
  i = math.max(1, math.min(#steps[s].levels, i + d)); show()
end
mp.add_forced_key_binding("RIGHT", "up", function() move(1) end, {repeatable = true})
mp.add_forced_key_binding("LEFT", "down", function() move(-1) end, {repeatable = true})
mp.add_forced_key_binding("ESC", "stop", function() mp.command("quit 4") end)
mp.add_forced_key_binding("ENTER", "take", function()
  local f = io.open(out, "a"); f:write(steps[s].name, " ", steps[s].levels[i], "\\n"); f:close()
  if s == #steps then mp.command("quit 0") else start(s + 1) end
end)
mp.register_event("file-loaded", function() start(1) end)
"""


def lua(value):
    if isinstance(value, dict):
        return "{" + ",".join(f"{k}={lua(v)}" for k, v in value.items()) + "}"
    if isinstance(value, list):
        return "{" + ",".join(map(lua, value)) + "}"
    return json.dumps(value)


def main():
    monitors = json.loads(subprocess.check_output(["hyprctl", "-j", "monitors"]))
    usable = [m for m in monitors if m["width"]]
    wanted = sys.argv[1] if len(sys.argv) > 1 else None
    found = [m for m in usable if wanted is None and m["focused"]
             or wanted and wanted.lower() in f"{m['name']} {m['description']}".lower()]
    if not found:
        sys.exit("No such monitor. Connected: " + ", ".join(f"{m['name']} ({m['model']})" for m in usable))
    monitor = found[0]
    if "hdr" not in monitor.get("colorManagementPreset", ""):
        sys.exit(f"{monitor['model']} is not in HDR mode now.")

    # The pattern must reach the screen unchanged; Hyprland would compress its highlights.
    subprocess.run(["hyprctl", "-q", "eval", 'hl.window_rule({match={class="^hdr-calibrate$"}, tonemap="off"})'],
                   check=True)
    with tempfile.TemporaryDirectory() as tmp:
        video, script, out = (os.path.join(tmp, n) for n in ("levels.mkv", "keys.lua", "out"))
        steps, frames = [], []
        for name, text, key, levels in STEPS:
            steps.append({"text": text, "name": key, "levels": levels, "first": len(frames),
                          "start": levels.index(START[name]) + 1})
            frames += [(name, n) for n in levels]
        encode = subprocess.Popen(
            ["ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "gbrp10le", "-s", f"{W}x{H}",
             "-r", "1", "-i", "-", "-c:v", "ffv1", "-g", "1", video], stdin=subprocess.PIPE)
        for kind, nits in frames:
            encode.stdin.write(picture(kind, nits))
        encode.stdin.close()
        if encode.wait():
            sys.exit("ffmpeg failed")
        with open(script, "w") as f:
            f.write(LUA % lua(steps))
        player = subprocess.run(
            ["mpv", "--no-config", "--really-quiet", "--pause", "--keep-open=always", "--no-osc",
             "--osd-level=0", "--cursor-autohide=always", "--wayland-app-id=hdr-calibrate", "--fs",
             f"--fs-screen-name={monitor['name']}", f"--script={script}",
             "--vo=gpu-next", "--gpu-context=waylandvk", "--target-colorspace-hint=yes",
             "--target-trc=pq", "--target-prim=bt.2020", "--target-peak=10000", "--tone-mapping=clip",
             "--hdr-compute-peak=no", "--scale=nearest", "--keepaspect=no", "--dither-depth=no",
             "--vf=format=gamma=pq:primaries=bt.2020:colorlevels=full:max-luma=10000",
             *os.environ.get("HDR_MPV_ARGS", "").split(), video],  # for tests: a small window
            env={**os.environ, "HDR_OUT": out})
        if player.returncode or not os.path.exists(out):
            sys.exit("Stopped, nothing measured.")
        print(f"-- {monitor['description']}")
        for line in open(out):
            key, value = line.split()
            print(f"    {key} = {value},")


if __name__ == "__main__":
    main()
