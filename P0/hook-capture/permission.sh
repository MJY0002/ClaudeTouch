#!/bin/sh
# P0: PermissionRequest-Hook, der auf eine externe Entscheidung wartet.
# Legt pending/<id>.json an und wartet bis zu WAIT Sekunden auf decisions/<id>
# (Inhalt "allow" oder "deny"). Entscheiden mit:  ./decide.sh allow|deny
# Ohne Entscheidung: keine Ausgabe, Exit 0 -> Claude Code zeigt den normalen Dialog.

WAIT=${CLAUDETOUCH_WAIT:-45}
ROOT="$HOME/Library/Application Support/ClaudeTouch/p0-permission"
mkdir -p "$ROOT/pending" "$ROOT/decisions" "$ROOT/log"

IN=$(cat)
ID="$(/bin/date +%s)-$$"
printf '%s\n' "$IN" > "$ROOT/pending/$ID.json"
printf '%s\n' "$IN" > "$ROOT/log/$ID-request.json"

n=0
while [ $n -lt $((WAIT * 5)) ]; do
  if [ -f "$ROOT/decisions/$ID" ]; then
    D=$(tr -d ' \n' < "$ROOT/decisions/$ID")
    rm -f "$ROOT/decisions/$ID" "$ROOT/pending/$ID.json"
    if [ "$D" = "allow" ]; then
      OUT='{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}'
    else
      OUT='{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"Abgelehnt über ClaudeTouch (P0-Test)"}}}'
    fi
    printf '%s\n' "$OUT" > "$ROOT/log/$ID-response.json"
    printf '%s\n' "$OUT"
    exit 0
  fi
  sleep 0.2
  n=$((n+1))
done

rm -f "$ROOT/pending/$ID.json"
echo "timeout" > "$ROOT/log/$ID-response.json"
exit 0
