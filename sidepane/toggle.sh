#!/usr/bin/env bash
# Bound to prefix+u in Herdr: show or hide the usage pane for the focused agent pane.
DIR="$HOME/.cache/herdr-sidepane"
export PATH="$HOME/.local/bin:$PATH"   # Herdr runs key commands without ~/.local/bin, where herdr lives
cur=$(herdr pane list 2>/dev/null | jq -r '[.result.panes[] | select(.focused)][0].pane_id // empty')   # 'pane current' is empty when Herdr runs us
[ -n "$cur" ] || exit 0

# Focus may be on the usage pane itself: map it back to its agent pane.
chat=$cur
for f in "$DIR"/*.side; do
  [ "$(cat "$f" 2>/dev/null)" = "$cur" ] && { chat=${f##*/}; chat=${chat#*_}; chat=${chat%.side}; chat=${chat/_/:}; break; }
done
agent=$(herdr pane get "$chat" 2>/dev/null | jq -r '.result.pane.agent // empty')
case "$agent" in copilot|claude) ;; *) exit 0 ;; esac
id="${agent}_${chat//:/_}"

if [ -f "$DIR/$id.open" ]; then
  rm -f "$DIR/$id.open"
  side=$(cat "$DIR/$id.side" 2>/dev/null)
  [ -n "$side" ] && herdr pane close "$side" >/dev/null 2>&1
else
  touch "$DIR/$id.open"
  rm -f "$DIR/$id.hb" "$DIR/$id.side"
  HERDR_PANE_ID=$chat HERDR_ENV=1 bash "$(dirname "$(readlink -f "$0")")/statusline.sh" "$agent" </dev/null
fi
