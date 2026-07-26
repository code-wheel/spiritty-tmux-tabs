#!/usr/bin/env bash
# Click handler for the tab strip: switch this client to the clicked
# session. The argument is tmux's mouse_status_range — empty when the
# click landed on a blank part of the line.
[[ -n "$1" ]] || exit 0
exec tmux switch-client -t "$1"
