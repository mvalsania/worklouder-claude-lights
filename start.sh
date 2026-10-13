#!/bin/bash
# Starts the Work Louder lights (feeder + helper, one process group) once; no-op if running. Log: lights.log
dir=$(cd "$(dirname "$0")" && pwd)
pid=$(cat "$dir/lights.pid" 2>/dev/null) && [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && exit 0
setsid nohup bash -c "python3 '$dir/feeder.py' & exec '$dir/run.sh' lights.ps1 '$(wslpath -w "$dir/slots.json")' '$(wslpath -w "$dir/pressed.txt")'" >> "$dir/lights.log" 2>&1 < /dev/null &
echo $! > "$dir/lights.pid"
