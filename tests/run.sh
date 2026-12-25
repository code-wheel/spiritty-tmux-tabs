#!/usr/bin/env bash
# spiritty tabs (once tmux-sessiontabs): the test suite. Throwaway tmux server, throwaway HOME, pane
# marks set by hand. Never touches a real session. Exit 0 = all green.

set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOCK_NAME="tabs-test"
SOCK_PATH="${TMUX_TMPDIR:-/tmp/tmux-$(id -u)}/$SOCK_NAME"
WORK=$(mktemp -d)
PASS=0 FAIL=0
CLIENT_PIDS=""

export HOME="$WORK/home"
mkdir -p "$HOME"

cleanup() {
    tmux -L "$SOCK_NAME" kill-server 2>/dev/null
    # shellcheck disable=SC2086  # a list of pids
    [[ -n "$CLIENT_PIDS" ]] && kill $CLIENT_PIDS 2>/dev/null
    rm -rf "$WORK"
}
trap cleanup EXIT

tt()  { TMUX="$SOCK_PATH,0,0" tmux "$@"; }
run() { TMUX="$SOCK_PATH,0,0" "$@"; }

# kill-server returns before the old server is gone, and a new-session sent in that gap reaches the dying one: "server
# exited unexpectedly", no new server, and every check after it fails (CI, 2026-12-17). So wait for its process to end.
stop_server() {
    local pid i
    pid=$(tmux -L "$SOCK_NAME" display-message -p '#{pid}' 2>/dev/null)
    tmux -L "$SOCK_NAME" kill-server 2>/dev/null
    [[ -n "$pid" ]] || return 0
    for (( i = 0; i < 100; i++ )); do
        kill -0 "$pid" 2>/dev/null || return 0
        sleep 0.05
    done
    echo "the test's tmux server ($pid) did not stop within 5 seconds" >&2
}

fresh_server() {
    stop_server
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

# Pane marks, the way any writer would set them.
mark() {  # mark <pane> <state> [since] [name] [label]
    tt set -p -t "$1" @agent_state "$2"
    [[ -n "${3:-}" ]] && tt set -p -t "$1" @agent_since "$3"
    [[ -n "${4:-}" ]] && tt set -p -t "$1" @agent_name "$4"
    [[ -n "${5:-}" ]] && tt set -p -t "$1" @agent_label "$5"
    return 0
}
unmark() {  # unmark <pane>
    local o
    for o in @agent_state @agent_since @agent_name @agent_label @agent_by; do
        tt set -pu -t "$1" "$o"
    done
}
upd()  { SESSIONTABS_NOW=${NOW:-1020} run "$ROOT/scripts/update_states.sh"; }
st()   { tt show-options -qv -t "=$1:" @sessiontabs_state; }
menu() { SESSIONTABS_NOW=${NOW:-1020} SESSIONTABS_MENU_PRINT=1 run "$ROOT/scripts/tab_menu.sh" "$1"; }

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
check "visit hook on session change" "$(tt show-hooks -g)" "client-session-changed[47] run-shell -b"
check "visit hook on attach" "$(tt show-hooks -g)" "client-attached[47]"

run bash "$ROOT/sessiontabs.tmux"
check "reload is idempotent (status stays 2)" "$(tt show-options -g status)" "status 2"
check "reload adds no second hook" "$(tt show-hooks -g | grep -c 'visit.sh')" "2"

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

echo "── @sessiontabs_agents switch ──"
fresh_server
run bash "$ROOT/sessiontabs.tmux"
check "default on: updater" "$(tt show-options -g 'status-format[1]')" "update_states.sh"
tt set -g @sessiontabs_agents off
run bash "$ROOT/sessiontabs.tmux"
out=$(tt show-options -g 'status-format[1]')
check_not "off: no updater" "$out" "update_states.sh"
check_not "off: no state option" "$out" '@sessiontabs_state'
check_not "off: hooks removed" "$(tt show-hooks -g)" "visit.sh"
for old in @sessiontabs_runwatch @sessiontabs_aquarium; do
    fresh_server
    tt set -g "$old" off
    run bash "$ROOT/sessiontabs.tmux"
    check "old switch $old is ignored" "$(tt show-options -g 'status-format[1]')" "update_states.sh"
done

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

echo "── no marks at all ──"
fresh_server
tmux -L "$SOCK_NAME" new-session -d -s other
upd
check "no marks: tab empty" "[$(st 0)]" "[]"
check "no marks: other tab empty" "[$(st other)]" "[]"
check "no marks: loop renders bare names" "$(tt display -p '#{S:#{session_name}#{@sessiontabs_state}|}')" "0|other|"
check "no marks: friendly menu row" "$(menu 0)" "no agents in this session"

echo "── each state ──"
state_case() {  # state_case <state> <expected>
    mark 0:0.0 "$1" 1000
    upd
    check "$1: tab glyph" "[$(st 0)]" "[$2]"
}
state_case working     " ◐"
state_case needs-input " ❓"
state_case "done"        " #[fg=green]✔"
state_case failed      " #[fg=red]✖"
mark 0:0.0 idle 1000; upd
check "idle: tab empty" "[$(st 0)]" "[]"
mark 0:0.0 bogus 1000; upd
check "unknown state: tab empty" "[$(st 0)]" "[]"
check "marks stay in their session" "[$(st other)]" "[]"
check "loop renders the option per session" \
    "$(mark 0:0.0 needs-input 1000; upd; tt display -p '#{S:#{session_name}#{@sessiontabs_state}|}')" "0 ❓|other|"

echo "── worst of several panes ──"
tt split-window -t 0:0
tt split-window -t 0:0
tt new-window -t 0:
mark 0:0.0 working 1000
mark 0:0.1 "done" 1000
mark 0:0.2 needs-input 1000
mark 0:1.0 failed 1000
mark other:0.0 working 1000
upd
check "failed outranks all" "$(st 0)" "#[fg=red]✖"
check "other session keeps its own state" "[$(st other)]" "[ ◐]"
unmark 0:1.0; upd
check "then needs-input" "[$(st 0)]" "[ ❓]"
unmark 0:0.2; upd
check "then done" "$(st 0)" "✔"
unmark 0:0.1; upd
check "then working" "[$(st 0)]" "[ ◐]"

echo "── unread, then visited ──"
fresh_server
run bash "$ROOT/sessiontabs.tmux"
mark 0:0.0 "done" 1000
upd
check "never visited: done is green" "$(st 0)" "#[fg=green]✔"
SESSIONTABS_NOW=1500 run "$ROOT/scripts/visit.sh" "$(tt display -p -t '=0:' '#{session_id}')"
check "visit writes our own session option" "$(tt show-options -qv -t '=0:' @sessiontabs_visited)" "1500"
upd
check "visited after done: plain" "[$(st 0)]" "[ ✔]"
mark 0:0.0 "done" 2000
NOW=2010 upd
check "done again after the visit: green again" "$(st 0)" "#[fg=green]✔"
tt set -u -t '=0:' @sessiontabs_visited

# A real client, so the hooks and the attached check run as in use.
# script(1) gives tmux a terminal; its flags differ on Linux and BSD. The client names its terminal type itself: a CI
# runner has no TERM tmux can use, and there `attach` exits at once (2026-12-05: 7 of 90 failed on GitHub only).
attach_client() {  # attach_client <session>
    local fifo="$WORK/client-in"
    rm -f "$fifo"; mkfifo "$fifo"
    sleep 60 > "$fifo" & CLIENT_PIDS="$CLIENT_PIDS $!"
    if [ -z "${TABS_TEST_PTY:-}" ] && script --version >/dev/null 2>&1; then
        TERM=xterm-256color script -qfc "tmux -L $SOCK_NAME attach -t $1" /dev/null < "$fifo" > /dev/null 2>&1 &
    else   # BSD script(1) wants a terminal on its own input, which a CI runner has not; Python's pty does not mind
        # (TABS_TEST_PTY=1 takes this way on Linux too, to try it)
        TERM=xterm-256color python3 -c 'import pty, sys; pty.spawn(sys.argv[1:])' tmux -L "$SOCK_NAME" attach -t "$1" < "$fifo" > /dev/null 2>&1 &
    fi
    CLIENT_PIDS="$CLIENT_PIDS $!"
    local i
    for (( i = 0; i < 50; i++ )); do
        [[ -n "$(tt list-clients -F '#{client_name}' 2>/dev/null)" ]] && return 0
        sleep 0.1
    done
    return 1
}
wait_visited() {  # wait_visited <session>: the hook runs in the background
    local i
    for (( i = 0; i < 50; i++ )); do
        [[ -n "$(tt show-options -qv -t "=$1:" @sessiontabs_visited)" ]] && return 0
        sleep 0.1
    done
}
tmux -L "$SOCK_NAME" new-session -d -s other
real=$(date +%s)
mark other:0.0 "done" $(( real - 5 ))
NOW=$real upd
check "real client: other is unread" "$(st other)" "#[fg=green]✔"
attach_client 0
check "real client: attached" "$(tt list-clients -F '#{client_session}')" "0"
wait_visited 0
v=$(tt show-options -qv -t '=0:' @sessiontabs_visited)
ok=0; [[ "$v" =~ ^[0-9]+$ ]] && (( v >= real )) && ok=1
check "attach hook stamps the visit time" "$ok" "1"
tt switch-client -c "$(tt list-clients -F '#{client_name}')" -t other
wait_visited other
NOW=$real upd
check_not "switching in clears the green" "$(st other)" "fg=green"
mark other:0.0 "done" $(( real + 100 ))
NOW=$(( real + 200 )) upd
check_not "done while you look: not green" "$(st other)" "fg=green"
check "looking counts as a visit" "$(tt show-options -qv -t '=other:' @sessiontabs_visited)" "$(( real + 200 ))"
mark 0:0.0 "done" $(( real + 300 ))
NOW=$(( real + 400 )) upd
check "the session you left still goes green" "$(st 0)" "#[fg=green]✔"
# The live status line runs the updater on its own; no manual call.
tt set -g status-interval 1
mark 0:0.0 failed "$real"
for (( i = 0; i < 40; i++ )); do [[ "$(st 0)" == *"✖"* ]] && break; sleep 0.1; done
check "live status line picks up a new mark" "$(st 0)" "#[fg=red]✖"
unmark 0:0.0
for (( i = 0; i < 40; i++ )); do [[ -z "$(st 0)" ]] && break; sleep 0.1; done
check "live status line drops a cleared mark" "[$(st 0)]" "[]"
# Let the client go fully before the next test restarts the server.
tt detach-client -a 2>/dev/null; tt detach-client 2>/dev/null
stop_server
# shellcheck disable=SC2086  # a list of pids
# shellcheck disable=SC2086  # the pids are a list, split on purpose
{ kill $CLIENT_PIDS; wait $CLIENT_PIDS; } 2>/dev/null
CLIENT_PIDS=""

echo "── marks taken away ──"
fresh_server
mark 0:0.0 failed 1000 claude-code "fix parser"
upd
check "marked: failed shows" "$(st 0)" "✖"
check "marked: menu row" "$(menu 0)" "[failed"
unmark 0:0.0
upd
check "unmarked: tab empty again" "[$(st 0)]" "[]"
check "unmarked: menu empty again" "$(menu 0)" "no agents in this session"

echo "── glyph and frame options ──"
fresh_server
mark 0:0.0 needs-input 1000
tt set -g @sessiontabs_glyph_needs_input 'N'
upd; check "own glyph option" "[$(st 0)]" "[ N]"
tt set -g @sessiontabs_glyph_needs_input ''
upd; check "glyph set to '' still wins" "[$(st 0)]" "[ ]"
tt set -gu @sessiontabs_glyph_needs_input
tt set -g @runwatch_glyph_waiting 'X'
tt set -g @aquarium_glyph_waiting 'Y'
tt set -g @runwatch_glyph_needs_input 'Z'
upd; check "other tools' glyph options ignored" "[$(st 0)]" "[ ❓]"
tt set -gu @runwatch_glyph_waiting; tt set -gu @aquarium_glyph_waiting; tt set -gu @runwatch_glyph_needs_input
for s in failed "done" working; do
    mark 0:0.0 "$s" 1000
    tt set -g "@sessiontabs_glyph_$s" 'G'
    upd; check "own $s glyph option" "$(st 0)" "G"
    tt set -gu "@sessiontabs_glyph_$s"
done
# Frames: 1020 / 1 = 1020, even, frame A; 1020 / 1020 = 1, odd, frame B.
mark 0:0.0 needs-input 1000
tt set -g @sessiontabs_glyph_needs_input 'A B'
tt set -g @sessiontabs_frame_seconds 1020
upd; check "frame seconds option" "[$(st 0)]" "[ B]"
tt set -g @sessiontabs_frame_seconds 1
upd; check "frame seconds option, other frame" "[$(st 0)]" "[ A]"
tt set -gu @sessiontabs_frame_seconds
tt set -g @runwatch_frame_seconds 1020
tt set -g status-interval 1
upd; check "other tools' frame option ignored" "[$(st 0)]" "[ A]"
tt set -gu @runwatch_frame_seconds
tt set -gu @sessiontabs_glyph_needs_input
# Working animates only while the window shows fresh output.
mark 0:0.0 working 1000
tt set -g @sessiontabs_glyph_working 'A B'
act=$(tt display -p -t 0:0 '#{window_activity}')
upd; check "working, quiet window: first frame" "[$(st 0)]" "[ A]"
want=A; (( act % 2 )) && want=B
NOW=$act upd; check "working, fresh output: animated frame" "[$(st 0)]" "[ $want]"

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
tmux -L "$SOCK_NAME" new-session -d -s mysess
tmux -L "$SOCK_NAME" new-session -d -s other
tt rename-window -t mysess:0 'api|v2'
tt split-window -t mysess:0
mark mysess:0.0 needs-input 1000 claude-code 'fix | parser'
mark mysess:0.1 working 500 codex
tt set -p -t mysess:0.0 @agent_by deskblock
mark other:0.0 working 1000 gemini
pane=$(tt display -p -t mysess:0.0 '#{pane_id}')
out=$(NOW=1100 menu mysess)
check "menu row: window, label, state, age, agent" "$out" "api|v2 · fix | parser  [needs-input 1m]  claude-code"
check "menu row: second agent, minutes" "$out" "[working 10m]  codex"
check "menu jump targets the session" "$out" "switch-client -t '=mysess'"
check "menu jump targets the pane" "$out" "select-pane -t '$pane'"
check_not "other sessions' agents excluded" "$out" "gemini"
tt set -pu -t mysess:0.1 @agent_since
tt set -pu -t mysess:0.1 @agent_name
check "no name or since: still listed" "$(menu mysess)" "[working]  agent"
check "hours" "$(NOW=8200 menu other)" "[working 2h]"
check "days" "$(NOW=200000 menu other)" "[working 2d]"
check "seconds" "$(NOW=1042 menu other)" "[working 42s]"
check "window/left/right ranges ignored" "[$(menu window)]" "[]"

echo "── no other tool's names ──"
hits=$(grep -rniE 'runwatch|aquarium' "$ROOT/sessiontabs.tmux" "$ROOT/scripts" "$ROOT/README.md" "$ROOT/tips.txt")
check "plugin and docs name no other watcher" "[$hits]" "[]"

echo
echo "════════════════════════════"
echo "PASS: $PASS   FAIL: $FAIL"
(( FAIL == 0 ))
