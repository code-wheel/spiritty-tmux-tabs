#!/usr/bin/env bash
# deskblock tabs (for tmux, once tmux-sessiontabs): the TPM entry point: renders every session as a clickable
# tab on its own status line, with optional per-session agent-state glyphs
# read from the pane marks (@agent_state and friends). Safe to run
# repeatedly (config reloads).
# Must stay bash-3.2 compatible (macOS).

CURRENT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/helpers.sh
source "$CURRENT_DIR/scripts/helpers.sh"

# Our slot in tmux's hook arrays: a fixed index keeps reloads from adding
# copies and leaves the user's own hooks (index 0) alone.
HOOK_INDEX=47

tmux_version_at_least() {
    local want="$1" have
    have=$(tmux -V | grep -oE '[0-9]+\.[0-9]+' | head -1)
    [[ -n "$have" ]] || return 1
    awk -v h="$have" -v w="$want" 'BEGIN { exit !(h + 0 >= w + 0) }'
}

# "bg=x,fg=y" -> "#[bg=x]#[fg=y]": comma-free style blocks, so a style can
# sit inside a #{?,,} conditional without ending the argument early.
style_blocks() {
    local s="$1"
    if [[ -n "$s" ]]; then printf '#[%s]' "${s//,/]#[}"; else printf '#[default]'; fi
}

wire_tabs() {
    local line style_raw cur_raw style current fmt status sep cur_bg ina_bg bar_bg
    local ledge_a="" redge_a="" ledge_i="" redge_i=""
    line=$(get_tmux_option "@sessiontabs_line" "1")
    [[ "$line" =~ ^[1-4]$ ]] || line=1

    style_raw=$(get_tmux_option "@sessiontabs_style" "dim")
    cur_raw=$(get_tmux_option "@sessiontabs_current_style" "reverse")
    style=$(style_blocks "$style_raw")
    current=$(style_blocks "$cur_raw")

    # Powerline separators: angled tab edges. Needs a Nerd/Powerline font
    # and explicit bg= colors in both tab styles — falls back to flat tabs
    # when either is missing.
    sep=$(get_tmux_option "@sessiontabs_separators" "flat")
    if [[ "$sep" == "powerline" ]]; then
        cur_bg=$(style_bg "$cur_raw"); ina_bg=$(style_bg "$style_raw")
        bar_bg=$(style_bg "$(get_tmux_option "status-style" "")")
        [[ -n "$bar_bg" ]] || bar_bg="default"
        if [[ -n "$cur_bg" && -n "$ina_bg" ]]; then
            ledge_a="#[fg=${cur_bg}]#[bg=${bar_bg}]"
            redge_a="#[fg=${cur_bg}]#[bg=${bar_bg}]"
            ledge_i="#[fg=${ina_bg}]#[bg=${bar_bg}]"
            redge_i="#[fg=${ina_bg}]#[bg=${bar_bg}]"
        fi
    fi

    # Each tab can carry the worst agent state in that session, read from
    # the pane marks. One updater #() sits OUTSIDE the loop (prints
    # nothing, runs once per status-interval) and writes a per-session
    # @sessiontabs_state option; the loop reads the option natively. Never
    # put a #() inside a format loop: tmux re-runs it without end and with
    # the wrong session. With no marks set it shows nothing, so 'on' is a
    # safe default. The hooks note when a client enters a session, for the
    # green "unread" done glyph.
    local updater="" suffix="" hook visit="run-shell -b \"$CURRENT_DIR/scripts/visit.sh '#{session_id}'\""
    if [[ "$(get_tmux_option "@sessiontabs_agents" "on")" == "on" ]]; then
        updater="#($CURRENT_DIR/scripts/update_states.sh)"
        suffix="#{@sessiontabs_state}"
        for hook in client-session-changed client-attached; do
            tmux set-hook -g "${hook}[$HOOK_INDEX]" "$visit"
        done
    else
        for hook in client-session-changed client-attached; do
            tmux set-hook -gu "${hook}[$HOOK_INDEX]"
        done
    fi

    local body=" #{session_name}${suffix} " tab first exclude
    tab="#[range=user|#{session_name}]"
    tab+="#{?#{==:#{session_name},#{client_session}},${ledge_a}${current}${body}${redge_a},${ledge_i}${style}${body}${redge_i}}"
    tab+="#[default]#[norange] "
    # @sessiontabs_exclude hides one session's tab entirely, for example a
    # viewer session that must never be entered from inside its own
    # nested client.
    exclude=$(get_tmux_option "@sessiontabs_exclude" "")
    if [[ -n "$exclude" ]]; then
        tab="#{?#{==:#{session_name},${exclude}},,${tab}}"
    fi
    # @sessiontabs_first pins one session's tab to the front (a dashboard
    # or table-of-contents session) regardless of name order: one #{S:}
    # loop renders only that session, a second renders everyone else.
    first=$(get_tmux_option "@sessiontabs_first" "")
    if [[ -n "$first" ]]; then
        fmt="${updater}#[align=left]"
        fmt+="#{S:#{?#{==:#{session_name},${first}},${tab},}}"
        fmt+="#{S:#{?#{==:#{session_name},${first}},,${tab}}}"
    else
        fmt="${updater}#[align=left]#{S:${tab}}"
    fi
    tmux set-option -g "status-format[$line]" "$fmt"

    # The tab line has to exist: raise `status` to at least line+1 (a plain
    # 'on' is one line). 'off' is respected — the user hid the bar.
    status=$(get_tmux_option "status" "on")
    case "$status" in
        on|1)  tmux set-option -g status $((line + 1)) ;;
        [2-5]) (( status <= line )) && tmux set-option -g status $((line + 1)) ;;
    esac
}

# Clicking a tab switches to that session. Window-list / left / right
# clicks keep tmux's default behavior. User ranges need tmux >= 3.4;
# older tmux still renders the tabs, just not clickable.
wire_click() {
    [[ "$(get_tmux_option "@sessiontabs_click" "on")" == "on" ]] || return 0
    tmux_version_at_least "3.4" || return 0
    tmux bind-key -T root MouseDown1Status \
        if-shell -F '#{||:#{==:#{mouse_status_range},window},#{||:#{==:#{mouse_status_range},left},#{==:#{mouse_status_range},right}}}' \
        'select-window -t=' \
        "run-shell \"$CURRENT_DIR/scripts/click.sh '#{mouse_status_range}'\""
}

# Right-click a tab for the closest thing tmux has to a browser tooltip:
# a menu of that session's agents with name, state and how long, from the
# pane marks; picking one jumps to it. (Replaces tmux's stock status right-click menu
# on the tab line; @sessiontabs_info off restores the default.)
wire_info() {
    [[ "$(get_tmux_option "@sessiontabs_info" "on")" == "on" ]] || return 0
    tmux_version_at_least "3.4" || return 0
    tmux bind-key -T root MouseDown3Status \
        run-shell "$CURRENT_DIR/scripts/tab_menu.sh '#{mouse_status_range}'"
}

wire_tabs
wire_click
wire_info
