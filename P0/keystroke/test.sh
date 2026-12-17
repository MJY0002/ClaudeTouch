#!/bin/sh
# P0 Test 4: Wie kommen Text, Enter und Esc in einen bestimmten Terminal.app-Tab?
# Öffnet ein eigenes Testfenster mit einem Byte-Leser, adressiert den Tab über sein TTY
# und probiert zwei Wege. Ergebnis: Log mit den Bytes, die wirklich ankamen.
#
# Beim ersten Lauf fragt macOS:
#   - "… möchte Terminal steuern" (Automation)         -> für Weg A nötig
#   - Bedienungshilfen für die aufrufende App            -> für Weg B nötig
# Fremde Fenster werden nicht berührt.

set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
LOG="$HOME/Library/Application Support/ClaudeTouch/p0-keystroke.log"
mkdir -p "$(dirname "$LOG")"
: > "$LOG"

mark() { echo "$(date +%s.%N 2>/dev/null || date +%s) MARK $1" >> "$LOG"; echo ">> $1"; }

# Testfenster öffnen, TTY und Fenster-ID merken
TTY=$(osascript <<EOF
tell application "Terminal"
  set t to do script "python3 '$HERE/reader.py' '$LOG'; exit"
  delay 1.5
  return tty of t
end tell
EOF
)
echo "Testfenster-TTY: $TTY"
mark "TTY=$TTY"

tab_by_tty='on findTab(theTTY)
  tell application "Terminal"
    repeat with w in windows
      repeat with t in tabs of w
        if tty of t is theTTY then return t
      end repeat
    end repeat
  end tell
  error "Tab nicht gefunden"
end findTab'

# Weg A: AppleScript "do script" in den per TTY gefundenen Tab, ohne Fokuswechsel
mark "A1 do script /clear"
osascript -e "$tab_by_tty" -e "tell application \"Terminal\" to do script \"/clear\" in my findTab(\"$TTY\")"
sleep 1
mark "A2 do script Esc (character id 27)"
osascript -e "$tab_by_tty" -e "tell application \"Terminal\" to do script (character id 27) in my findTab(\"$TTY\")"
sleep 1

# Fokus: Testtab nach vorne holen (Button "Claude-Fenster nach vorne")
mark "F1 Fokus auf Tab"
osascript -e "tell application \"Terminal\"
  repeat with w in windows
    repeat with t in tabs of w
      if tty of t is \"$TTY\" then
        set selected tab of w to t
        set index of w to 1
      end if
    end repeat
  end repeat
  activate
end tell"
sleep 1

# Weg B: System Events, echte Tastendrücke an das vorderste Fenster (braucht Bedienungshilfen)
mark "B1 keystroke /compact + Return"
osascript -e 'tell application "System Events" to keystroke "/compact"' -e 'tell application "System Events" to key code 36' || mark "B1 FEHLER (Bedienungshilfen?)"
sleep 1
mark "B2 key code 53 (Esc)"
osascript -e 'tell application "System Events" to key code 53' || mark "B2 FEHLER"
sleep 1

# Leser beenden
osascript -e "$tab_by_tty" -e "tell application \"Terminal\" to do script \"QQQ\" in my findTab(\"$TTY\")"
sleep 1
echo
echo "==== Angekommene Bytes ===="
cat "$LOG"
