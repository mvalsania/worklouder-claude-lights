#!/usr/bin/env python3
# Claude Code hook: records each session's state for the Work Louder lights helper.
# working = prompt sent / tool running; needs_input = permission prompt; stopped = turn ended (Claude Code's
# own state file then decides needs-input vs completed). SessionEnd removes the session.
import json, os, sys, time

STATUS_DIR = os.path.expanduser("~/.claude/wl-status")

def main():
    try: hook = json.load(sys.stdin)
    except ValueError: return
    sid, event = hook.get("session_id"), hook.get("hook_event_name")
    if not sid: return
    path = os.path.join(STATUS_DIR, sid + ".json")
    if event == "SessionEnd":
        try: os.remove(path)
        except OSError: pass
        return
    if event in ("UserPromptSubmit", "PreToolUse"): state = "working"
    elif event == "Notification":
        if "permission" not in (hook.get("message") or "").lower(): return
        state = "needs_input"
    elif event == "Stop": state = "stopped"
    else: return
    os.makedirs(STATUS_DIR, exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w") as f: json.dump({"state": state, "ts": time.time(), "cwd": hook.get("cwd", "")}, f)
    os.replace(tmp, path)

main()
