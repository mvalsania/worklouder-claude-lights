#!/bin/bash
# Runs a Work Louder board script (.ps1) from this folder only, via Windows PowerShell.
set -e
dir=$(cd "$(dirname "$0")" && pwd)
name=$(basename "$1"); shift || true
[[ "$name" == *.ps1 && -f "$dir/$name" ]] || { echo "usage: run.sh <script.ps1 in $dir> [args]"; exit 1; }
args=""; for a in "$@"; do args+=" '${a//\'/\'\'}'"; done
cmd="& { $(cat "$dir/$name") }$args"
enc=$(printf '%s' "$cmd" | iconv -t UTF-16LE | base64 -w0)
ps=powershell.exe; head -1 "$dir/$name" | grep -q "^#pwsh" && ps=pwsh.exe
$ps -NoProfile -EncodedCommand "$enc" 2>&1 | grep --line-buffered -v -E '#< CLIXML|<Objs '
