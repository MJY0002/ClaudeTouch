#!/bin/sh
# P0: schneidet jede Hook-Meldung von Claude Code unverändert mit.
# Schreibt pro Ereignis eine .json (stdin, roh) und eine .env (Prozess-/Terminal-Kontext).
# Gibt nichts aus und endet mit 0, beeinflusst Claude Code also nicht.

DIR="$HOME/Library/Application Support/ClaudeTouch/p0-capture"
mkdir -p "$DIR"

IN=$(cat)
EV=$(printf '%s' "$IN" | /usr/bin/jq -r '.hook_event_name // "unknown"' 2>/dev/null)
TS=$(/bin/date +%Y%m%d-%H%M%S)
BASE="$DIR/$TS-$$-$EV"

printf '%s\n' "$IN" > "$BASE.json"

{
  echo "hook_pid=$$"
  echo "hook_ppid=$PPID"
  echo "TERM_PROGRAM=$TERM_PROGRAM"
  echo "TERM_SESSION_ID=$TERM_SESSION_ID"
  echo "ITERM_SESSION_ID=$ITERM_SESSION_ID"
  echo "CLAUDE_PROJECT_DIR=$CLAUDE_PROJECT_DIR"
  echo "--- Prozesskette ab Hook-Elternprozess ---"
  P=$PPID
  i=0
  while [ "$P" -gt 1 ] && [ $i -lt 8 ]; do
    /bin/ps -o pid=,ppid=,tty=,comm= -p "$P"
    P=$(/bin/ps -o ppid= -p "$P" | tr -d ' ')
    i=$((i+1))
  done
} > "$BASE.env" 2>&1

exit 0
