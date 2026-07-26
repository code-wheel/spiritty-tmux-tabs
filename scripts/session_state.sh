#!/usr/bin/env bash
# Worst agent state in one session, as a glyph — read from tmux-shepherd's
# cache (a file read, never an LLM call). Every session with agents shows
# its state, working included; sessions without agents stay blank. Glyphs
# come from the shared @shepherd_glyph_* options (same names and defaults
# as tmux-shepherd), so tabs, segment, and titles always agree.
# Must stay bash-3.2 compatible (macOS).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
source "$CURRENT_DIR/helpers.sh"

session="$1"
[[ -n "$session" ]] || exit 0

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-shepherd"
REPORT="$CACHE_DIR/last_report"
LAST="$CACHE_DIR/last_check"
[[ -f "$REPORT" && -f "$LAST" ]] || exit 0

# SESSIONTABS_NOW overrides the clock for deterministic tests.
now=${SESSIONTABS_NOW:-$(date +%s)}
(( now - $(cat "$LAST") <= 900 )) || exit 0

# Attention rank: error > spinning > waiting > done > working.
rank=0
while read -r pane state _; do
    [[ "$pane" == "PANE" || -z "$pane" ]] && continue
    [[ "${pane%%:*}" == "$session" ]] || continue
    case "$state" in
        error)    (( rank < 5 )) && rank=5 ;;
        spinning) (( rank < 4 )) && rank=4 ;;
        waiting)  (( rank < 3 )) && rank=3 ;;
        done)     (( rank < 2 )) && rank=2 ;;
        working)  (( rank < 1 )) && rank=1 ;;
    esac
done < "$REPORT"

period=$(frame_period)

case "$rank" in
    5) printf ' #[fg=red]%s'   "$(glyph_frame "$(get_tmux_option "@shepherd_glyph_error"    "✖")" "$now" "$period")" ;;
    4) printf ' %s'            "$(glyph_frame "$(get_tmux_option "@shepherd_glyph_spinning" "🔄")" "$now" "$period")" ;;
    3) printf ' %s'            "$(glyph_frame "$(get_tmux_option "@shepherd_glyph_waiting"  "❓")" "$now" "$period")" ;;
    2) printf ' #[fg=green]%s' "$(glyph_frame "$(get_tmux_option "@shepherd_glyph_done"     "✔")" "$now" "$period")" ;;
    1) printf ' %s'            "$(glyph_frame "$(get_tmux_option "@shepherd_glyph_working"  "◐ ◓ ◑ ◒")" "$now" "$period")" ;;
esac
