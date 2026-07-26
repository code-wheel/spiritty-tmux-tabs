#!/usr/bin/env bash
# "Tooltip" for a session tab. tmux has no hover events, so right-click is
# the closest thing to a browser tooltip: a menu listing this session's
# agents with their state and the classifier's reason — pick one to jump
# straight to it. Reads tmux-shepherd's cached report; never an LLM call.
# Must stay bash-3.2 compatible (macOS).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
source "$CURRENT_DIR/helpers.sh"

range="$1"
case "$range" in ""|window|left|right) exit 0 ;; esac
session="$range"

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/tmux-shepherd"
REPORT="$CACHE_DIR/last_report"

args=()
if [[ -f "$REPORT" ]]; then
    while read -r pane state reason; do
        [[ "$pane" == "PANE" || -z "$pane" ]] && continue
        [[ "${pane%%:*}" == "$session" ]] || continue
        win=${pane%.*}
        label=$(tmux display-message -p -t "$pane" '#{window_name}' 2>/dev/null)
        [[ -n "$label" ]] || label="$pane"
        label="${label%% · *}"   # base name; the task label is added from the cache
        d=$(cat "$CACHE_DIR/desc-$(san "$pane")" 2>/dev/null || echo "")
        args+=("$label${d:+ — $d}  [$state]  $reason" "" \
               "run-shell \"tmux switch-client -t '$session' ; tmux select-window -t '$win'\"")
    done < "$REPORT"
fi
(( ${#args[@]} > 0 )) || args=("no watched agents in this session" "" "")

if [[ -n "${SESSIONTABS_MENU_PRINT:-}" ]]; then
    printf '%s\n' "${args[@]}"
    exit 0
fi
exec tmux display-menu -T " #[bold]$session " "${args[@]}"
