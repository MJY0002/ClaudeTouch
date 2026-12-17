#!/bin/sh
# Entscheidet die älteste offene Freigabe-Anfrage: ./decide.sh allow|deny
ROOT="$HOME/Library/Application Support/ClaudeTouch/p0-permission"
case "$1" in allow|deny) ;; *) echo "Nutzung: $0 allow|deny"; exit 1;; esac
F=$(ls -1 "$ROOT/pending" 2>/dev/null | sort | head -1)
[ -z "$F" ] && { echo "Keine offene Anfrage."; exit 1; }
ID="${F%.json}"
/usr/bin/jq -c '{tool_name, tool_input}' "$ROOT/pending/$F" 2>/dev/null
echo "$1" > "$ROOT/decisions/$ID"
echo "-> $1 für $ID"
