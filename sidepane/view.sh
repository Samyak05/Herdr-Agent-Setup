#!/usr/bin/env bash
# Runs inside the side pane and renders the status JSON for one Herdr agent pane.
chat=$1
agent=$2
case "$agent" in copilot|claude) ;; *) exit 2 ;; esac
id="${agent}_${chat//:/_}"
DIR="$HOME/.cache/herdr-sidepane"
SELF=$(readlink -f "$0")
R=$'\e[0m' B=$'\e[1m' DIM=$'\e[2m'
RED=$'\e[38;5;203m' YEL=$'\e[38;5;221m' GRN=$'\e[38;5;114m' CYN=$'\e[38;5;117m'
MAG=$'\e[38;5;183m' ORG=$'\e[38;5;215m' GRY=$'\e[38;5;242m'

pcol() { local p=${1%.*}; ((p>=80)) && printf %s "$RED" && return; ((p>=50)) && printf %s "$YEL" && return; printf %s "$GRN"; }
bar() { # pct width -> colored bar
  local p=${1%.*} w=$2 n i s=""; ((w<1)) && return
  n=$(( (p*w+50)/100 )); ((n>w)) && n=$w
  for ((i=0;i<w;i++)); do ((i<n)) && s+="█" || s+="░"; done
  printf '%s%s%s' "$(pcol "$p")" "${s:0:n}" "$GRY${s:n}$R"; }
tok() { awk -v t="$1" 'BEGIN{ if(t>=1e6) printf (t%1e6?"%.2fM":"%dM"), t/1e6;
  else if(t>=1e5) printf "%dk", t/1e3; else if(t>=1e3) printf "%.1fk", t/1e3; else printf "%d", t }'; }
left() { # epoch -> "2h10m"
  local s=$(( $1 - $(date +%s) )); ((s<0)) && s=0
  local d=$((s/86400)) h=$((s%86400/3600)) m=$((s%3600/60))
  ((d>0)) && printf '%dd%dh' $d $h || { ((h>0)) && printf '%dh%02dm' $h $m || printf '%dm' $m; }; }
hdr() { local t=" $1 " c=$2 n; n=$((W-${#t}-1)); ((n<0)) && n=0
  printf '%s%s%s%s%s\n' "$c$B" "─$t" "$R$GRY" "$(printf '─%.0s' $(seq 1 $n))" "$R"; }
kv() { printf ' %s%-7s%s %s\n' "$DIM" "$1" "$R" "$2"; }
pctrow() { # label pct
  local bw=$((W-10)); [ -z "$2" ] && { printf ' %-3s %s--%s\n' "$1" "$GRY" "$R"; return; }
  printf ' %s%-3s%s %s %s%3d%%%s\n' "$B" "$1" "$R" "$(bar "$2" $bw)" "$(pcol "$2")$B" "${2%.*}" "$R"; }

draw() {
  W=$(( $(tput cols) - 1 )); ((W<14)) && W=14   # 1 spare col: a full line + \e[K would erase the last char
  local f="$DIR/$id.json"
  if [ ! -s "$f" ]; then printf '%s waiting for %s…%s\n' "$DIM" "$agent" "$R"; return; fi
  # \x1f separator, not tab: bash merges repeated tabs, so an empty field shifts every later value
  IFS=$'\x1f' read -r ctxp used size model metric dur add del r5 r5at r7 r7at cache effort < <(jq -r --arg agent "$agent" '
    def num: (tonumber? // 0) | floor;
    def epoch: if type == "number" then floor
      elif type == "string" then (tonumber? // (sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z") | fromdateiso8601?) // "")
      else "" end;
    def pct: if . == null then "" else (tonumber? // 0 | floor) end;
    (.context_window // {}) as $c |
    if $agent == "copilot" then
      [ (($c.current_context_used_percentage // $c.used_percentage // 0) | num),
        (($c.current_context_tokens // $c.last_call_input_tokens // 0) | num),
        (($c.displayed_context_limit // $c.context_window_size // 0) | num),
        (.model.display_name // .model.id // "?"),
        (.cost.total_premium_requests // 0),
        (.cost.total_duration_ms // 0 | num),
        (.cost.total_lines_added // 0 | num),
        (.cost.total_lines_removed // 0 | num), "", "", "", "", "", "" ]
    else
      [ (($c.used_percentage // 0) | num),
        (($c.total_input_tokens //
          ((($c.current_usage // {}) | .input_tokens // 0) +
           (($c.current_usage // {}) | .cache_creation_input_tokens // 0) +
           (($c.current_usage // {}) | .cache_read_input_tokens // 0))) | num),
        (($c.context_window_size // 0) | num),
        (.model.display_name // .model.id // "?"),
        (.cost.total_cost_usd // 0),
        (.cost.total_duration_ms // 0 | num),
        (.cost.total_lines_added // 0 | num),
        (.cost.total_lines_removed // 0 | num),
        (.rate_limits.five_hour.used_percentage | pct),
        (.rate_limits.five_hour.resets_at // null | epoch),
        (.rate_limits.seven_day.used_percentage | pct),
        (.rate_limits.seven_day.resets_at // null | epoch),
        (($c.current_usage // {}) as $u
          | (($u.input_tokens // 0) + ($u.cache_creation_input_tokens // 0) + ($u.cache_read_input_tokens // 0)) as $t
          | if $t > 0 then (($u.cache_read_input_tokens // 0) * 100 / $t | floor) else "" end),
        (.effort.level // "") ]
    end | map(tostring) | join("\u001f")' "$f")

  hdr CONTEXT "$CYN"
  pctrow ctx "$ctxp"
  if ((size>0)); then
    printf ' %s%s%s %s/ %s%s\n' "$B$CYN" "$(tok "$used")" "$R" "$GRY" "$(tok "$size")" "$R"
    kv free "$(tok $((size>used ? size-used : 0)))"
  fi
  echo
  if [ -n "$r5$r7" ]; then
    hdr USAGE "$YEL"
    pctrow 5h "$r5"
    [ -n "$r5at" ] && printf ' %s↻ %s  in %s%s\n' "$GRY" "$(date -d "@$r5at" +%H:%M)" "$(left "$r5at")" "$R"
    pctrow 7d "$r7"
    [ -n "$r7at" ] && printf ' %s↻ %s  in %s%s\n' "$GRY" "$(date -d "@$r7at" '+%a %H:%M')" "$(left "$r7at")" "$R"
    echo
  fi
  hdr SESSION "$ORG"
  # effort goes beside the model, or on the next line if the pane is too narrow
  if [ -z "$effort" ]; then kv model "$B$model$R"
  elif (( 10 + ${#model} + ${#effort} <= $(tput cols) )); then kv model "$B$model$R $DIM$effort$R"
  else kv model "$B$model$R"; kv "" "$DIM$effort$R"
  fi
  if [ "$agent" = copilot ]; then
    kv premium "$GRN$metric$R req"
  else
    cost=$(awk -v value="$metric" 'BEGIN {printf "$%.2f", value}')
    kv cost "$GRN$cost$R"
  fi
  kv time "$(left $(( $(date +%s) + dur/1000 )))"
  kv lines "$GRN+$add$R $RED-$del$R"
  [ -n "$cache" ] && kv cache "$(pcol $((100-cache)))$cache%$R hit"
}

cleanup() { rm -f "$DIR/$id.hb" "$DIR/$id.side"; printf '\e[?1000l\e[?1006l'; tput cnorm; }
# Click anywhere in the pane: flip collapsed/expanded, then let statusline.sh
# close this pane and split a new one at the other width.
toggle() {
  if [ -f "$DIR/$id.open" ]; then rm -f "$DIR/$id.open"; else touch "$DIR/$id.open"; fi
  trap - EXIT; printf '\e[?1000l\e[?1006l'
  rm -f "$DIR/$id.hb" "$DIR/$id.side"
  HERDR_PANE_ID=$chat setsid bash "$(dirname "$SELF")/statusline.sh" "$agent" </dev/null >/dev/null 2>&1 &
  exec sleep 30   # stop touching the heartbeat; statusline.sh closes this pane
}
trap cleanup EXIT; trap 'exit 0' HUP TERM INT; trap 'dirty=1' WINCH
printf '\e[?1000h\e[?1006h'   # ask Herdr to forward mouse clicks (SGR format)
tput civis; lsize=""; lmt=""; shown=""; force=1; dirty=1; n=0; me=$(stat -c %.9Y "$SELF")
while :; do
  touch "$DIR/$id.hb"
  # reload in place if the script was updated
  # bash -n: a broken edit must not kill every viewer at once
  [ "$(stat -c %.9Y "$SELF")" != "$me" ] && bash -n "$SELF" && { trap - EXIT; exec bash "$SELF" "$chat" "$agent"; }
  size="$(tput cols)x$(tput lines)"; mt=$(stat -c %.9Y "$DIR/$id.json" 2>/dev/null)
  [ "$size" != "$lsize" ] && { dirty=1; force=1; }
  [ "$mt" != "$lmt" ] && dirty=1
  if ((dirty)); then dirty=0; lsize=$size; lmt=$mt
    # build the frame first; paint only if it differs from what's on screen (cuts repaints = less flicker)
    frame=$(draw); frame=${frame//$'\n'/$'\e[K\n'}
    if ((force)) || [ "$frame" != "$shown" ]; then
      force=0; shown=$frame; printf '\e[H%s\e[K\e[J' "$frame"
    fi
  fi
  # every ~5s: stop when the chat pane is gone or the agent has exited
  if (( n++ % 5 == 0 )); then
    current_agent=$(herdr pane get "$chat" 2>/dev/null | jq -r '.result.pane.agent // empty')
    if [ "$current_agent" != "$agent" ]; then cleanup; herdr pane close "$HERDR_PANE_ID" >/dev/null 2>&1; exit 0; fi
  fi
  # countdowns tick: redraw once a minute anyway
  (( n % 60 == 0 )) && dirty=1
  # wait up to 1s for input; a left-button press arrives as ESC [ < 0 ; x ; y M
  if IFS= read -rsn1 -t 1 c && [ "$c" = $'\e' ] && IFS= read -rs -d M -t 0.1 rest && [[ $rest == '[<0;'* ]]; then
    toggle
  fi
done
