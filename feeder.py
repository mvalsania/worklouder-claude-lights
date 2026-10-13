#!/usr/bin/env python3
# Mirrors Claude Code's background-session list (~/.claude/jobs/*/state.json) into slots.json for the lights
# helper: top 5 rows in the left-arrow list's order (needs input, working, completed; newest finish first).
# "unreviewed" = done and not opened since it finished (opening a session bumps updatedAt past lastTerminalAt).
import glob, json, os, time
from datetime import datetime

JOBS = os.path.expanduser("~/.claude/jobs")
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "slots.json")
LIVE = os.path.expanduser("~/.claude/wl-status")        # instant per-session state from hooks (wl-status.py)
LEDGER = os.path.join(HERE, "reviewed.json")            # sessionId -> time you last reviewed it
PRESSED = os.path.join(HERE, "pressed.txt")             # session ids opened from the board (written by lights.ps1)
GROUP = {"blocked": "needs_input", "working": "working", "done": "completed"}
RANK = {"needs_input": 0, "working": 1, "completed": 2}

def ts(v):
    return datetime.fromisoformat(v.replace("Z", "+00:00")).timestamp() if v else 0.0

def load(path, default):
    try:
        with open(path) as f: return json.load(f)
    except (OSError, ValueError):
        return default

reviewed = load(LEDGER, {})

def note_reviewed(sid, when):
    if when > reviewed.get(sid, 0):
        reviewed[sid] = when
        with open(LEDGER + ".tmp", "w") as f: json.dump(reviewed, f)
        os.replace(LEDGER + ".tmp", LEDGER)

def slots():
    try:
        with open(PRESSED) as f: ids = f.read().split()
        os.remove(PRESSED)
        for sid in ids: note_reviewed(sid, time.time())
    except OSError:
        pass
    rows = []
    for path in glob.glob(os.path.join(JOBS, "*", "state.json")):
        try:
            with open(path) as f: j = json.load(f)
        except (OSError, ValueError):
            continue
        sid = j.get("sessionId", "")
        group = GROUP.get(j.get("state"), "working")
        updated = ts(j.get("updatedAt"))
        last = ts(j.get("lastTerminalAt") or j.get("updatedAt") or j.get("createdAt"))
        live = load(os.path.join(LIVE, sid + ".json"), None)
        if live and live.get("ts", 0) > updated:      # Claude Code's file lags; a newer hook event wins
            if live["state"] != "stopped": group = live["state"]
            elif group == "working": group, last = "completed", max(last, live["ts"])  # until its verdict lands
        if group == "completed" and updated - last > 5:   # opening a finished session can bump updatedAt
            note_reviewed(sid, updated)
        unreviewed = group == "completed" and reviewed.get(sid, 0) < last
        rows.append({"sid": sid, "name": j.get("name", ""), "state": group, "ts": last, "unreviewed": unreviewed})
    rows.sort(key=lambda r: (RANK[r["state"]], -r["ts"]))
    return rows[:5]

last = None
while True:
    cur = json.dumps(slots())
    if cur != last:
        with open(OUT + ".tmp", "w") as f: f.write(cur)
        os.replace(OUT + ".tmp", OUT)
        last = cur
    time.sleep(0.15)
