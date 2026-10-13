# Work Louder Creator Micro 2: Claude Code agent lights (Windows + WSL)

Turns a Work Louder Creator Micro 2 into a Codex-Micro-style status board for Claude Code
background sessions, without the Work Louder Input app.

- The 5 agent keys show the top 5 rows of Claude Code's background-session list (the left-arrow view),
  in the same order: Needs input, Working, Completed (newest first).
- Colours: amber pulsing = needs input, blue = working, green slow pulse = done but not reviewed,
  solid green = done and reviewed, off = empty row. The ring glows amber while anything needs input.
- Pressing agent key N opens row N of that list.

## How it works

| Piece | Runs in | Job |
|---|---|---|
| `feeder.py` | WSL | Reads Claude Code's session list (`~/.claude/jobs/*/state.json`) every 0.15 s, overlays instant hook states, keeps a review ledger, writes `slots.json` |
| `wl-status.py` | WSL, as a Claude Code hook | Records working / permission-prompt / stopped per session the moment it happens (Claude Code's own file lags) |
| `lights.ps1` | Windows, PowerShell 7 | Holds the HID connection (USB or Bluetooth), sends per-key colours, listens for key presses and drives the list with arrow keys |
| `wl7.ps1` | Windows, PowerShell 7 | Small CLI: `call <method> <json>`, `pull` / `push` files on the device (keymap backup and restore, SHA-1 verified) |
| `run.sh` | WSL | Runs a `.ps1` from this folder through `pwsh.exe -EncodedCommand` (works where script files must be signed) |
| `start.sh` / `stop.sh` | WSL | Start once (pid file) / stop the whole process group |

The board speaks JSON-RPC over its vendor HID collection (usage page 0xFF00): 64-byte reports
`[0x06, 0x02, length, up to 61 bytes of UTF-8]`, each message framed as `\r\n{json}\r\n`.
Per-key colour (`v.oai.thstatus`) only applies to keys whose keycode is `KV_OAI_AG00`..`AG19`,
so layer 1 of `examples/keymap.layer1-agents.json` puts five of those on the frosted-key positions.
Protocol details come from [creator-micro-kit](https://github.com/00cyre/creator-micro-kit) (macOS);
this repo is a Windows port of the parts needed here.

Tested on firmware 0.6.3. Windows PowerShell 5.1's WinRT `HidDevice` can send but cannot receive
(it cannot subscribe to WinRT events), hence PowerShell 7 with a plain `FileStream` on the HID path.

## Setup

1. Back up the current keymap: `./run.sh wl7.ps1 pull keymap.json {} "$(wslpath -w backup/keymap.json)"`
   (pull chunks one process at a time if you see corruption at byte 1024).
2. Edit a copy so your agent keys are `KV_OAI_AG00`..`AG04`, then
   `./run.sh wl7.ps1 push keymap.json {} "$(wslpath -w my-keymap.json)"`. Quit Input first: two writers corrupt the file.
3. Add the hook to `~/.claude/settings.json` for `UserPromptSubmit`, `PreToolUse`, `Notification`, `Stop`, `SessionEnd`:
   `python3 /path/to/wl-status.py` (async), and `/path/to/start.sh` on `SessionStart`.
4. `./start.sh`. Log: `lights.log`.

Black keycaps hide most of the light; frosted 1u MX caps on the agent keys make the colours readable.

## Caveats

- Claude Code's background-session file format is undocumented and may change between versions (written against 2.1.296).
- "Reviewed" is tracked locally: pressing a session's key marks it reviewed; opening it from the list only sometimes leaves a trace.
- Unofficial; not affiliated with Work Louder or Anthropic. Writing the keymap can misconfigure the device; keep a backup.

MIT licence.
