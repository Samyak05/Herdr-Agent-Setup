#!/usr/bin/env bash
set -eu

agent=${1:-}
case "$agent" in copilot|claude) ;; *) exit 2 ;; esac
input=$(cat)
[ "${HERDR_ENV:-}" = 1 ] && [ -n "${HERDR_PANE_ID:-}" ] || exit 0

DIR="$HOME/.cache/herdr-sidepane"
mkdir -p "$DIR"
id="${agent}_${HERDR_PANE_ID//:/_}"
# Empty input = re-split requested by the viewer's toggle; keep the last data.
if [ -n "$input" ]; then
  printf '%s' "$input" > "$DIR/$id.tmp"
  mv "$DIR/$id.tmp" "$DIR/$id.json"
fi

# The viewer refreshes this heartbeat once a second.
hb="$DIR/$id.hb"
if [ -f "$hb" ] && [ $(( $(date +%s) - $(stat -c %Y "$hb") )) -lt 10 ]; then
  exit 0
fi

exec 9>"$DIR/$id.lock"
flock -n 9 || exit 0
rm -f "$DIR/$id.side"

# Remove orphaned usage panes in this tab, but keep panes owned by either agent.
tab=$(herdr pane get "$HERDR_PANE_ID" 2>/dev/null | jq -r '.result.pane.tab_id // empty')
live=$(cat "$DIR"/*.side 2>/dev/null || true)
if [ -n "$tab" ]; then
  herdr pane list 2>/dev/null \
    | jq -r --arg t "$tab" '.result.panes[] | select(.tab_id==$t and .label=="usage") | .pane_id' \
    | while read -r pane; do
        grep -qxF "$pane" <<<"$live" || herdr pane close "$pane" >/dev/null 2>&1 || true
      done
fi

width=$(herdr pane layout --pane "$HERDR_PANE_ID" 2>/dev/null \
  | jq -r --arg p "$HERDR_PANE_ID" '.result.layout.panes[] | select(.pane_id==$p) | .rect.width')
[ -n "$width" ] && [ "$width" -ge 70 ] || exit 0
# Hidden by default: only toggle.sh (Ctrl+B U) opens it, by calling us with empty input.
# A normal status update (after compaction, restart...) never opens it.
if [ -n "$input" ]; then rm -f "$DIR/$id.open"; fi
[ -f "$DIR/$id.open" ] || exit 0
ratio=$(awk -v width="$width" 'BEGIN {printf "%.3f", 1-26/width}')
side=$(herdr pane split "$HERDR_PANE_ID" --direction right --ratio "$ratio" --no-focus 2>/dev/null \
  | jq -r '.result.pane.pane_id // empty')
[ -n "$side" ] || exit 0

printf '%s\n' "$side" > "$DIR/$id.side"
touch "$hb"
herdr pane rename "$side" usage >/dev/null 2>&1
viewer="$(dirname "$(readlink -f "$0")")/view.sh"
herdr pane run "$side" "exec bash $(printf %q "$viewer") $(printf %q "$HERDR_PANE_ID") $(printf %q "$agent")" >/dev/null 2>&1
