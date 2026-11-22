#!/usr/bin/env bash
# tmux-sessiontabs test suite. Throwaway tmux server, throwaway HOME,
# stubbed runwatch cache — never touches a real session. Exit 0 = all green.

set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOCK_NAME="tabs-test"
SOCK_PATH="${TMUX_TMPDIR:-/tmp/tmux-$(id -u)}/$SOCK_NAME"
WORK=$(mktemp -d)
PASS=0 FAIL=0

# Isolate HOME and the runwatch cache the state script reads.
export HOME="$WORK/home"
mkdir -p "$HOME"
export XDG_CACHE_HOME="$WORK/cache"
SHEP="$XDG_CACHE_HOME/runwatch"
OLD_SHEP="$XDG_CACHE_HOME/tmux-aquarium"

cleanup() {
    tmux -L "$SOCK_NAME" kill-server 2>/dev/null
    rm -rf "$WORK"
}
trap cleanup EXIT

tt()  { TMUX="$SOCK_PATH,0,0" tmux "$@"; }
run() { TMUX="$SOCK_PATH,0,0" "$@"; }

fresh_server() {
    tmux -L "$SOCK_NAME" kill-server 2>/dev/null
    rm -rf "$SHEP" "$OLD_SHEP"
    tmux -L "$SOCK_NAME" -f /dev/null new-session -d -x 200 -y 50
}

check() {  # check <description> <actual> <expected-substring>
    local desc="$1" actual="$2" want="$3"
    if [[ "$actual" == *"$want"* ]]; then
        echo "ok   - $desc"; PASS=$((PASS+1))
    else
        echo "FAIL - $desc"
        echo "       expected substring: $want"
        echo "       actual: $actual"
        FAIL=$((FAIL+1))
    fi
}

check_not() {
    local desc="$1" actual="$2" bad="$3"
    if [[ "$actual" != *"$bad"* ]]; then
        echo "ok   - $desc"; PASS=$((PASS+1))
    else
        echo "FAIL - $desc (found forbidden: $bad)"; FAIL=$((FAIL+1))
    fi
}

echo "── sessiontabs.tmux wiring ──"
fresh_server
run bash "$ROOT/sessiontabs.tmux"
out=$(tt show-options -g 'status-format[1]')
check "tab loop wired on line 1" "$out" '#{S:'
check "tabs are clickable ranges" "$out" 'range=user|#{session_name}'
check "current session highlighted per client" "$out" 'client_session'
check "state updater outside the loop" "$out" "update_states.sh)#[align=left]#{S:"
check "loop reads per-session state option" "$out" '#{@sessiontabs_state}'
check "status raised to two lines" "$(tt show-options -g status)" "status 2"

run bash "$ROOT/sessiontabs.tmux"
check "reload is idempotent (status stays 2)" "$(tt show-options -g status)" "status 2"

fresh_server
tt set -g @sessiontabs_line 2
run bash "$ROOT/sessiontabs.tmux"
check "custom line honored" "$(tt show-options -g 'status-format[2]')" '#{S:'
check "status raised past custom line" "$(tt show-options -g status)" "status 3"

fresh_server
tt set -g status off
run bash "$ROOT/sessiontabs.tmux"
check "status off is respected" "$(tt show-options -g status)" "status off"

fresh_server
tt set -g @sessiontabs_style 'bg=red,fg=blue'
run bash "$ROOT/sessiontabs.tmux"
out=$(tt show-options -g 'status-format[1]')
check "comma style split into blocks" "$out" '#[bg=red]#[fg=blue]'

# The on/off switch: @sessiontabs_runwatch, old @sessiontabs_aquarium as fallback.
switch_case() {  # switch_case <label> <runwatch|-> <aquarium|-> <on|off>
    fresh_server
    [[ "$2" != - ]] && tt set -g @sessiontabs_runwatch "$2"
    [[ "$3" != - ]] && tt set -g @sessiontabs_aquarium "$3"
    run bash "$ROOT/sessiontabs.tmux"
    local out; out=$(tt show-options -g 'status-format[1]')
    if [[ "$4" == on ]]; then
        check "switch $1: updater" "$out" "update_states.sh"
        check "switch $1: state option" "$out" '@sessiontabs_state'
    else
        check_not "switch $1: no updater" "$out" "update_states.sh"
        check_not "switch $1: no state option" "$out" '@sessiontabs_state'
    fi
}
switch_case "neither (default on)" - - on
switch_case "new off only" off - off
switch_case "old off only" - off off
switch_case "both, new on wins" on off on
switch_case "both, new off wins" off on off

echo "── sparkline turn ticks on tabs ──"
fresh_server
mkdir -p "$SHEP"
SESS=$(tt display -p '#{session_name}')
tt set -g @sessiontabs_spark 4
{ printf 'PANE STATE WHY\n'
  printf '%s:1.1 working busy\n' "$SESS"
  printf '%s:1.2 working busy\n' "$SESS"; } > "$SHEP/last_report"
echo 1000 > "$SHEP/last_check"
printf '01c2' > "$SHEP/act-${SESS}_1.1"     # c = level 2 turn tick
printf '0300' > "$SHEP/act-${SESS}_1.2"
SESSIONTABS_NOW=1020 run "$ROOT/scripts/update_states.sh"
state=$(tt show-options -t "$SESS" @sessiontabs_state)
check "tab spark renders the turn tick" "$state" "✓"
check "max-merge keeps the higher neighbor" "$state" "▄"
tt set -g @sessiontabs_spark 0

echo "── @sessiontabs_exclude: a session with no tab ──"
fresh_server
tmux -L "$SOCK_NAME" new-session -d -s zhidden
tt set -g @sessiontabs_exclude "zhidden"
run bash "$ROOT/sessiontabs.tmux"
check "exclude conditional wraps the tab" \
    "$(tt show-options -g 'status-format[1]')" '==:#{session_name},zhidden},,'
out=$(tt display -p '#{E:status-format[1]}')
check_not "excluded session renders no tab" "$out" "zhidden"
tt set -gu @sessiontabs_exclude
tmux -L "$SOCK_NAME" kill-session -t zhidden

echo "── @sessiontabs_first: pinned table-of-contents tab ──"
fresh_server
tmux -L "$SOCK_NAME" new-session -d -s zzz
tt set -g @sessiontabs_first "zzz"
run bash "$ROOT/sessiontabs.tmux"
fmtv=$(tt show-options -g 'status-format[1]')
check "pin renders two loops" "$(grep -o '#{S:' <<< "$fmtv" | wc -l | tr -d ' ')" "2"
check "pin matches the named session" "$fmtv" '==:#{session_name},zzz'
out=$(tt display -p '#{E:status-format[1]}')
ordered=0; [[ "$out" == *"zzz"*" 0 "* ]] && ordered=1
check "pinned tab renders before name order" "$ordered" "1"
tt set -g @sessiontabs_first ""
run bash "$ROOT/sessiontabs.tmux"
check "unset: single loop again" \
    "$(tt show-options -g 'status-format[1]' | grep -o '#{S:' | wc -l | tr -d ' ')" "1"
tmux -L "$SOCK_NAME" kill-session -t zzz

echo "── update_states.sh ──"
fresh_server
mkdir -p "$SHEP"
SESS=$(tt display -p '#{session_name}')
printf 'PANE STATE WHY\n%s:1.1 waiting question\n' "$SESS" > "$SHEP/last_report"
echo 1000 > "$SHEP/last_check"
SESSIONTABS_NOW=1020 run "$ROOT/scripts/update_states.sh"
check "option set from runwatch cache" "$(tt show-options -t "$SESS" @sessiontabs_state)" "❓"
check "loop renders the option per session" "$(tt display -p '#{S:#{session_name}#{@sessiontabs_state}|}')" "$SESS ❓|"
printf 'PANE STATE WHY\n%s:1.1 working busy\n' "$SESS" > "$SHEP/last_report"
SESSIONTABS_NOW=1020 run "$ROOT/scripts/update_states.sh"
check "working session shows the working glyph" "$(tt display -p '#{S:#{session_name}#{@sessiontabs_state}|}')" "$SESS ◐|"
printf 'PANE STATE WHY\n%s:1.1 done finished\n' "$SESS" > "$SHEP/last_report"
SESSIONTABS_NOW=1020 run "$ROOT/scripts/update_states.sh"
check "unread done tab is green" "$(tt show-options -t "$SESS" @sessiontabs_state)" "fg=green"
touch "$SHEP/seen-${SESS}_1.1"
SESSIONTABS_NOW=1020 run "$ROOT/scripts/update_states.sh"
check_not "seen done tab: green fades" "$(tt show-options -t "$SESS" @sessiontabs_state)" "fg=green"
rm -f "$SHEP/seen-${SESS}_1.1"
printf 'PANE STATE WHY\n%s:1.1 working busy\n' "$SESS" > "$SHEP/last_report"
tt set -g @aquarium_glyph_working '⚙'
SESSIONTABS_NOW=1020 run "$ROOT/scripts/update_states.sh"
check "shared glyph option honored on tabs" "$(tt display -p '#{S:#{session_name}#{@sessiontabs_state}|}')" "$SESS ⚙|"
tt set -gu @aquarium_glyph_working

echo "── powerline separators ──"
PL_R=$'\xee\x82\xb0'   # U+E0B0 solid right edge
fresh_server
tt set -g @sessiontabs_separators powerline
tt set -g @sessiontabs_style 'bg=#3b4252,fg=#81a1c1'
tt set -g @sessiontabs_current_style 'bg=#81a1c1,fg=#2e3440'
run bash "$ROOT/sessiontabs.tmux"
out=$(tt show-options -g 'status-format[1]')
check "angled edges present" "$out" "$PL_R"
check "edge colored from the tab bg" "$out" "#[fg=#3b4252]"
fresh_server
tt set -g @sessiontabs_separators powerline   # default styles carry no bg=
run bash "$ROOT/sessiontabs.tmux"
check_not "no bg colors: falls back to flat" "$(tt show-options -g 'status-format[1]')" "$PL_R"

echo "── click binding ──"
fresh_server
run bash "$ROOT/sessiontabs.tmux"
out=$(tt list-keys -T root | grep MouseDown1Status)
check "click handler bound" "$out" "click.sh"
check "window clicks keep default" "$out" "select-window"

fresh_server
tt set -g @sessiontabs_click off
run bash "$ROOT/sessiontabs.tmux"
check_not "click off: binding untouched" "$(tt list-keys -T root | grep MouseDown1Status)" "click.sh"

echo "── right-click info menu ──"
fresh_server
run bash "$ROOT/sessiontabs.tmux"
check "info menu bound on right-click" "$(tt list-keys -T root | grep MouseDown3Status)" "tab_menu.sh"
fresh_server
tt set -g @sessiontabs_info off
run bash "$ROOT/sessiontabs.tmux"
check_not "info off: right-click untouched" "$(tt list-keys -T root | grep MouseDown3Status)" "tab_menu.sh"
mkdir -p "$SHEP"
printf 'PANE STATE WHY\nmysess:1.1 waiting question for you\nother:1.1 working busy\n' > "$SHEP/last_report"
printf 'refactoring parser\n' > "$SHEP/desc-mysess_1.1"
out=$(SESSIONTABS_MENU_PRINT=1 run "$ROOT/scripts/tab_menu.sh" mysess)
check "menu row carries state and reason" "$out" "[waiting]  question for you"
check "menu row carries the AI task label" "$out" "— refactoring parser"
check "menu jump targets the session" "$out" "switch-client -t 'mysess'"
check_not "other sessions' agents excluded" "$out" "busy"
check "window/left/right ranges ignored" "[$(SESSIONTABS_MENU_PRINT=1 run "$ROOT/scripts/tab_menu.sh" window)]" "[]"
rm -rf "$SHEP"
out=$(SESSIONTABS_MENU_PRINT=1 run "$ROOT/scripts/tab_menu.sh" mysess)
check "no runwatch: friendly empty row" "$out" "no watched agents"

echo "── session_state.sh ──"
mkdir -p "$SHEP"
printf 'PANE STATE WHY\nmysess:1.1 waiting question\nother:1.1 error crashed\n' > "$SHEP/last_report"
echo 1000 > "$SHEP/last_check"
check "waiting session: help icon" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)" " ❓"
check "error session: red cross" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" other)" "#[fg=red]✖"
check "unlisted session: empty" "[$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" nosuch)]" "[]"

printf 'PANE STATE WHY\nmysess:1.1 waiting q\nmysess:2.1 error boom\n' > "$SHEP/last_report"
check "error outranks waiting in one session" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)" "#[fg=red]✖"

printf 'PANE STATE WHY\nmysess:1.1 working busy\nmysess:2.1 done fin\n' > "$SHEP/last_report"
check "done outranks working" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)" "#[fg=green]✔"

printf 'PANE STATE WHY\nmysess:1.1 working busy\n' > "$SHEP/last_report"
check "working session: portal frame" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)" " ◐"

printf 'PANE STATE WHY\nmysess:1.1 spinning circling\n' > "$SHEP/last_report"
check "spinning session: spin glyph" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)" " 🔄"

printf 'PANE STATE WHY\nmysess:1.1 done finished\n' > "$SHEP/last_report"
check "done session: green checkmark" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)" "#[fg=green]✔"

echo "── tab sparklines ──"
tt set -g @sessiontabs_spark 4
printf 'PANE STATE WHY\nmysess:1.1 waiting q\n' > "$SHEP/last_report"
printf '0730' > "$SHEP/act-mysess_1.1"
check "session sparkline on the tab" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)" " ❓ ▁█▄▁"
printf 'PANE STATE WHY\nmysess:1.1 working a\nmysess:2.1 working b\n' > "$SHEP/last_report"
printf '0202' > "$SHEP/act-mysess_1.1"
printf '0033' > "$SHEP/act-mysess_2.1"
check "multi-agent rings max-merged" "$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)" "▁▃▄▄"
tt set -gu @sessiontabs_spark
rm -f "$SHEP"/act-*

printf 'PANE STATE WHY\nmysess:1.1 waiting q\n' > "$SHEP/last_report"
check "stale watcher: empty" "[$(SESSIONTABS_NOW=99999 run "$ROOT/scripts/session_state.sh" mysess)]" "[]"

rm -rf "$SHEP"
check "no runwatch cache: empty" "[$(SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess)]" "[]"

echo "── runwatch (formerly tmux-aquarium) names ──"
st() { SESSIONTABS_NOW=1020 run "$ROOT/scripts/session_state.sh" mysess; }
stub() {  # stub <dir> <state> — a fresh report in one cache folder
    mkdir -p "$1"
    printf 'PANE STATE WHY\nmysess:1.1 %s from-%s\n' "$2" "${1##*/}" > "$1/last_report"
    echo 1000 > "$1/last_check"
}
fresh_server

# Glyph options.
tt set -g @runwatch_glyph_waiting 'N'
stub "$SHEP" waiting
check "glyph: new name only" "$(st)" " N"
tt set -gu @runwatch_glyph_waiting
tt set -g @aquarium_glyph_waiting 'O'
check "glyph: old name only" "$(st)" " O"
tt set -g @runwatch_glyph_waiting 'N'
check "glyph: both, new wins" "$(st)" " N"
tt set -g @runwatch_glyph_waiting ''
check "glyph: new set to '' still wins" "[$(st)]" "[ ]"
tt set -gu @runwatch_glyph_waiting
tt set -gu @aquarium_glyph_waiting
check "glyph: neither, default" "$(st)" " ❓"

# Frame seconds: 1020 / 1 = 1020 → frame 0 (A); / 1020 = 1 → frame 1 (B).
tt set -g @runwatch_glyph_spinning 'A B'
stub "$SHEP" spinning
tt set -g @runwatch_frame_seconds 1020
check "frame seconds: new name only" "$(st)" " B"
tt set -gu @runwatch_frame_seconds
tt set -g @aquarium_frame_seconds 1020
check "frame seconds: old name only" "$(st)" " B"
tt set -g @runwatch_frame_seconds 1
check "frame seconds: both, new wins" "$(st)" " A"
tt set -gu @runwatch_frame_seconds
tt set -gu @aquarium_frame_seconds
tt set -gu @runwatch_glyph_spinning

# Cache folder: report, unread marker, and the right-click menu.
rm -rf "$SHEP" "$OLD_SHEP"
stub "$SHEP" waiting
check "cache: new folder only" "$(st)" " ❓"
check "menu: new folder only" "$(SESSIONTABS_MENU_PRINT=1 run "$ROOT/scripts/tab_menu.sh" mysess)" "from-runwatch"
rm -rf "$SHEP"
stub "$OLD_SHEP" waiting
check "cache: old folder only" "$(st)" " ❓"
check "menu: old folder only" "$(SESSIONTABS_MENU_PRINT=1 run "$ROOT/scripts/tab_menu.sh" mysess)" "from-tmux-aquarium"
stub "$SHEP" error
check "cache: both, new wins" "$(st)" "✖"
check "menu: both, new wins" "$(SESSIONTABS_MENU_PRINT=1 run "$ROOT/scripts/tab_menu.sh" mysess)" "from-runwatch"
rm -rf "$SHEP"
mv "$OLD_SHEP" "$SHEP"
ln -s "$SHEP" "$OLD_SHEP"
stub "$SHEP" waiting
check "cache: after runwatch's move (old path a symlink)" "$(st)" " ❓"
rm -rf "$SHEP" "$OLD_SHEP"

stub "$SHEP" done
check "unread: new folder, no marker: green" "$(st)" "fg=green"
touch "$SHEP/seen-mysess_1.1"
check_not "unread: new folder, marker: not green" "$(st)" "fg=green"
rm -rf "$SHEP"
stub "$OLD_SHEP" done
check "unread: old folder, no marker: green" "$(st)" "fg=green"
touch "$OLD_SHEP/seen-mysess_1.1"
check_not "unread: old folder, marker: not green" "$(st)" "fg=green"
stub "$SHEP" done
check "unread: both, new folder's (missing) marker wins" "$(st)" "fg=green"
touch "$SHEP/seen-mysess_1.1"
rm -f "$OLD_SHEP/seen-mysess_1.1"
check_not "unread: both, new folder's marker wins" "$(st)" "fg=green"
rm -rf "$SHEP" "$OLD_SHEP"

# No XDG_CACHE_HOME: the folders under the throwaway HOME.
stub "$HOME/.cache/tmux-aquarium" waiting
check "HOME cache: old folder only" "$(XDG_CACHE_HOME='' st)" " ❓"
stub "$HOME/.cache/runwatch" error
check "HOME cache: both, new wins" "$(XDG_CACHE_HOME='' st)" "✖"
rm -rf "$HOME/.cache"

echo
echo "════════════════════════════"
echo "PASS: $PASS   FAIL: $FAIL"
(( FAIL == 0 ))
