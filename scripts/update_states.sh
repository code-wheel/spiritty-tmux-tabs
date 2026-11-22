#!/usr/bin/env bash
# Refresh each session's @sessiontabs_state user option from runwatch's
# (formerly tmux-aquarium) cache. Runs from a single #() at the FRONT of
# the tab line, outside the #{S:} loop — a #() inside a format loop is
# re-run unboundedly with the wrong session context, while session
# options are resolved natively per loop iteration. Prints nothing; its
# only effect is the options.
# Must stay bash-3.2 compatible (macOS).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

while IFS= read -r s; do
    tmux set-option -t "$s" @sessiontabs_state \
        "$("$CURRENT_DIR/session_state.sh" "$s")" 2>/dev/null
done < <(tmux list-sessions -F '#{session_name}' 2>/dev/null)
exit 0
