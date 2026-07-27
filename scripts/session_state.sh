#!/usr/bin/env bash
# Worst agent state in one session, as a glyph — read from tmux-aquarium's
# cache (a file read, never an LLM call). Every session with agents shows
# its state, working included; sessions without agents stay blank. Glyphs
# come from the shared @aquarium_glyph_* options (same names and defaults
# as tmux-aquarium), so tabs, segment, and titles always agree.
# Must stay bash-3.2 compatible (macOS).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
source "$CURRENT_DIR/helpers.sh"

session="$1"
[[ -n "$session" ]] || exit 0

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-aquarium"
REPORT="$CACHE_DIR/last_report"
LAST="$CACHE_DIR/last_check"
[[ -f "$REPORT" && -f "$LAST" ]] || exit 0

# SESSIONTABS_NOW overrides the clock for deterministic tests.
now=${SESSIONTABS_NOW:-$(date +%s)}
(( now - $(cat "$LAST") <= 900 )) || exit 0

# Attention rank: error > spinning > waiting > done > working.
# A done that has been SEEN (tmux-aquarium's unread marker cleared) does
# not earn the green.
rank=0
unseen_done=0
while read -r pane state _; do
    [[ "$pane" == "PANE" || -z "$pane" ]] && continue
    [[ "${pane%%:*}" == "$session" ]] || continue
    case "$state" in
        error)    (( rank < 5 )) && rank=5 ;;
        spinning) (( rank < 4 )) && rank=4 ;;
        waiting)  (( rank < 3 )) && rank=3 ;;
        done)     (( rank < 2 )) && rank=2
                  [[ -f "$CACHE_DIR/seen-$(san "$pane")" ]] || unseen_done=1 ;;
        working)  (( rank < 1 )) && rank=1 ;;
    esac
done < "$REPORT"

# Tab sparkline: the session's agents' activity rings, max-merged and
# rendered as block chars ("@sessiontabs_spark" ticks; 0 = off).
spark=""
spark_n=$(get_tmux_option "@sessiontabs_spark" "0")
[[ "$spark_n" =~ ^[0-9]+$ ]] || spark_n=0
if (( rank > 0 && spark_n > 0 )); then
    merged=""
    while read -r pane state _; do
        [[ "$pane" == "PANE" || -z "$pane" ]] && continue
        [[ "${pane%%:*}" == "$session" ]] || continue
        act=$(cat "$CACHE_DIR/act-$(san "$pane")" 2>/dev/null || echo "")
        act="000000000000000000000000${act}"
        act=${act:$(( ${#act} - spark_n ))}
        if [[ -z "$merged" ]]; then
            merged=$act
        else
            m=""
            letters="abcdefgh"
            for (( j = 0; j < spark_n; j++ )); do
                a=${act:j:1}; b=${merged:j:1}
                va=$(spark_val "$a"); vb=$(spark_val "$b")
                if (( va >= vb )); then v=$va; else v=$vb; fi
                # A turn tick on either agent survives the max-merge.
                case "$a$b" in
                    *[a-h]*) m+=${letters:$v:1} ;;
                    *)       m+=$v ;;
                esac
            done
            merged=$m
        fi
    done < "$REPORT"
    if [[ -n "$merged" ]]; then
        blocks=""
        for (( j = 0; j < ${#merged}; j++ )); do
            case "${merged:j:1}" in
                [a-h]) blocks+="✓" ;;   # turn tick: an answer landed here
                0) blocks+="▁" ;; 1) blocks+="▂" ;; 2) blocks+="▃" ;; 3) blocks+="▄" ;;
                4) blocks+="▅" ;; 5) blocks+="▆" ;; 6) blocks+="▇" ;; *) blocks+="█" ;;
            esac
        done
        spark=" $blocks"
    fi
fi

# The working animation follows the OUTPUT: only animate when some agent
# in the session produced output in the latest tick.
live=0
if (( rank == 1 )); then
    while read -r pane state _; do
        [[ "$pane" == "PANE" || -z "$pane" ]] && continue
        [[ "${pane%%:*}" == "$session" ]] || continue
        ts=$(tmux display-message -p -t "$pane" '#{window_activity}' 2>/dev/null || echo "")
        if [[ "$ts" =~ ^[0-9]+$ ]] && (( ts > 0 )); then
            (( now - ts <= 4 )) && live=1
        else
            a=$(cat "$CACHE_DIR/act-$(san "$pane")" 2>/dev/null || echo "")
            [[ -n "$a" ]] && (( $(spark_val "${a: -1}") > 0 )) && live=1
        fi
    done < "$REPORT"
fi

period=$(frame_period)

case "$rank" in
    5) printf ' #[fg=red]%s'   "$(glyph_frame "$(get_tmux_option "@aquarium_glyph_error"    "✖")" "$now" "$period")${spark}" ;;
    4) printf ' %s'            "$(glyph_frame "$(get_tmux_option "@aquarium_glyph_spinning" "🔄")" "$now" "$period")${spark}" ;;
    3) printf ' %s'            "$(glyph_frame "$(get_tmux_option "@aquarium_glyph_waiting"  "❓")" "$now" "$period")${spark}" ;;
    2) if (( unseen_done )); then
           printf ' #[fg=green]%s' "$(glyph_frame "$(get_tmux_option "@aquarium_glyph_done" "✔")" "$now" "$period")${spark}"
       else
           printf ' %s' "$(glyph_frame "$(get_tmux_option "@aquarium_glyph_done" "✔")" "$now" "$period")${spark}"
       fi ;;
    1) g=$(get_tmux_option "@aquarium_glyph_working" "◐ ◓ ◑ ◒")
       if (( live )); then g=$(glyph_frame "$g" "$now" "$period"); else g=${g%% *}; fi
       printf ' %s%s' "$g" "$spark" ;;
esac
