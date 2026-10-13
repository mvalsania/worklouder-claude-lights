#!/bin/bash
# Stops the Work Louder lights helper (kills its whole process group, including the Windows pwsh child).
dir=$(cd "$(dirname "$0")" && pwd)
pid=$(cat "$dir/lights.pid" 2>/dev/null) && [ -n "$pid" ] && kill -- -"$pid" 2>/dev/null
rm -f "$dir/lights.pid"
