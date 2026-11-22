#!/usr/bin/env bash
# Hook target: a client just entered this session, so note the time.
# A done agent stays green on its tab until a visit after it finished.
[[ -n "$1" ]] || exit 0
exec tmux set-option -t "$1" @sessiontabs_visited "${SESSIONTABS_NOW:-$(date +%s)}"
