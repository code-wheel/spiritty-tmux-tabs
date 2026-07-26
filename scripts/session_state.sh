#!/usr/bin/env bash
# Worst agent state in one session, as a glyph — read from tmux-shepherd's
# cache (a file read, never an LLM call). Prints nothing when shepherd
# isn't installed, its watcher is stale, or the session's agents are just
# working — tabs stay calm unless something needs a human.
# Must stay bash-3.2 compatible (macOS).

session="$1"
[[ -n "$session" ]] || exit 0

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-shepherd"
REPORT="$CACHE_DIR/last_report"
LAST="$CACHE_DIR/last_check"
[[ -f "$REPORT" && -f "$LAST" ]] || exit 0

# SESSIONTABS_NOW overrides the clock for deterministic tests.
now=${SESSIONTABS_NOW:-$(date +%s)}
(( now - $(cat "$LAST") <= 900 )) || exit 0

best=""
while read -r pane state _; do
    [[ "$pane" == "PANE" || -z "$pane" ]] && continue
    [[ "${pane%%:*}" == "$session" ]] || continue
    case "$state" in
        error)    best="error" ;;
        spinning) [[ "$best" != "error" ]] && best="spinning" ;;
        waiting)  [[ "$best" != "error" && "$best" != "spinning" ]] && best="waiting" ;;
        done)     [[ -z "$best" ]] && best="done" ;;
    esac
done < "$REPORT"

case "$best" in
    error)    printf ' ✖' ;;
    spinning) printf ' 🔄' ;;
    waiting)  if (( (now / 15) % 2 )); then printf ' ⌛'; else printf ' ⏳'; fi ;;
    done)     printf ' #[fg=green]✔' ;;
esac
