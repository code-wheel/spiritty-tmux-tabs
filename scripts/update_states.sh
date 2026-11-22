#!/usr/bin/env bash
# Set each session's @sessiontabs_state to the worst agent state among its
# panes, read from the pane marks (@agent_state, @agent_since) with one
# list-panes call. Runs from a single #() at the front of the tab line,
# outside the #{S:} loop: a #() inside a format loop is re-run without end
# and with the wrong session, while session options resolve per loop
# iteration. Prints nothing; its only effect is the options.
# Must stay bash-3.2 compatible (macOS).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
source "$CURRENT_DIR/helpers.sh"

# SESSIONTABS_NOW overrides the clock for tests.
now=${SESSIONTABS_NOW:-$(date +%s)}

rows=$(tmux list-panes -a -F '#{session_id}|#{session_attached}|#{@sessiontabs_visited}|#{@sessiontabs_state}|#{@agent_state}|#{@agent_since}|#{window_activity}' 2>/dev/null) || exit 0

# Glyph options are read only when some pane carries a mark.
glyphs_read=0
read_glyphs() {
    (( glyphs_read )) && return
    glyphs_read=1
    period=$(get_tmux_option "@sessiontabs_frame_seconds" "$(get_tmux_option "status-interval" "15")")
    g_failed=$(get_tmux_option "@sessiontabs_glyph_failed" "✖")
    g_input=$(get_tmux_option "@sessiontabs_glyph_needs_input" "❓")
    g_done=$(get_tmux_option "@sessiontabs_glyph_done" "✔")
    g_working=$(get_tmux_option "@sessiontabs_glyph_working" "◐ ◓ ◑ ◒")
}

# The tab suffix for one session. Order: failed > needs-input > done >
# working. idle and unknown states show nothing.
render() {  # <rank> <unread> <live>
    case "$1" in
        4) printf ' #[fg=red]%s' "$(glyph_frame "$g_failed" "$now" "$period")" ;;
        3) printf ' %s' "$(glyph_frame "$g_input" "$now" "$period")" ;;
        2) if (( $2 )); then
               printf ' #[fg=green]%s' "$(glyph_frame "$g_done" "$now" "$period")"
           else
               printf ' %s' "$(glyph_frame "$g_done" "$now" "$period")"
           fi ;;
        1) if (( $3 )); then printf ' %s' "$(glyph_frame "$g_working" "$now" "$period")"
           else printf ' %s' "${g_working%% *}"; fi ;;
    esac
}

# list-panes -a lists each session's panes together, so one pass with a
# flush on every change of session is enough (no associative arrays in
# bash 3.2). All option writes go out in one tmux call.
cmds=()
sid="" rank=0 unread=0 live=0 stamp=0 old=""
flush() {
    [[ -n "$sid" ]] || return
    local out=""
    (( rank > 0 )) && { read_glyphs; out=$(render "$rank" "$unread" "$live"); }
    [[ "$out" != "$old" ]] && cmds+=(set-option -t "$sid" @sessiontabs_state "$out" \;)
    (( stamp )) && cmds+=(set-option -t "$sid" @sessiontabs_visited "$now" \;)
}

while IFS='|' read -r s attached visited cur state since activity; do
    if [[ "$s" != "$sid" ]]; then
        flush
        sid=$s rank=0 unread=0 live=0 stamp=0 old=$cur
    fi
    [[ "$visited" =~ ^[0-9]+$ ]] || visited=0
    [[ "$since" =~ ^[0-9]+$ ]] || since=0
    case "$state" in
        failed)      (( rank < 4 )) && rank=4 ;;
        needs-input) (( rank < 3 )) && rank=3 ;;
        done)        (( rank < 2 )) && rank=2
                     # Unread: it became done after the last visit. A
                     # session someone is looking at right now is visited.
                     if (( since > visited )); then
                         if (( attached > 0 )); then stamp=1; else unread=1; fi
                     fi ;;
        working)     (( rank < 1 )) && rank=1
                     # Animate only while the window shows fresh output.
                     [[ "$activity" =~ ^[0-9]+$ ]] && (( activity > 0 && now - activity <= 4 )) && live=1 ;;
    esac
done <<< "$rows"
flush

(( ${#cmds[@]} > 0 )) && tmux "${cmds[@]}" 2>/dev/null
exit 0
