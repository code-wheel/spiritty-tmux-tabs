#!/usr/bin/env bash
# Right-click menu for a session tab. tmux has no hover, so this is the
# closest thing to a tooltip: one row per agent in the session, with its
# name, state, how long and task label, all from the pane marks. Pick a
# row to jump to that pane.
# Must stay bash-3.2 compatible (macOS).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
source "$CURRENT_DIR/helpers.sh"

range="$1"
case "$range" in ""|window|left|right) exit 0 ;; esac
session="$range"
now=${SESSIONTABS_NOW:-$(date +%s)}

# Free text (window name, label) goes last, after a tab, so a '|' in it
# can't shift the fields before it.
args=()
while IFS='|' read -r pane state since name rest; do
    [[ -n "$state" ]] || continue
    win=${rest%%$'\t'*}
    label=${rest#*$'\t'}
    age=""
    [[ "$since" =~ ^[0-9]+$ ]] && (( since > 0 && now >= since )) && age=" $(short_age $(( now - since )))"
    args+=("$win${label:+ · $label}  [$state$age]  ${name:-agent}" "" \
           "run-shell \"tmux switch-client -t '=$session' ; tmux select-window -t '$pane' ; tmux select-pane -t '$pane'\"")
done < <(tmux list-panes -s -t "=$session" \
    -F "#{pane_id}|#{@agent_state}|#{@agent_since}|#{@agent_name}|#{window_name}	#{@agent_label}" 2>/dev/null)
(( ${#args[@]} > 0 )) || args=("no agents in this session" "" "")

if [[ -n "${SESSIONTABS_MENU_PRINT:-}" ]]; then
    printf '%s\n' "${args[@]}"
    exit 0
fi
exec tmux display-menu -T " #[bold]$session " "${args[@]}"
