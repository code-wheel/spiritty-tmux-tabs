# shellcheck shell=bash
# Shared helpers for tmux-tips scripts. Must stay bash-3.2 compatible (macOS).

get_tmux_option() {
    local option="$1" default="$2" value
    value=$(tmux show-option -gqv "$option")
    # An empty value is ambiguous: the option may be unset, or the user may
    # have deliberately set it to '' (e.g. to disable a key or the prefix).
    # Only fall back to the default when the option truly isn't set.
    if [[ -z "$value" ]] && ! tmux show-options -g 2>/dev/null | grep -q "^${option}[[:space:]]"; then
        value="$default"
    fi
    echo "$value"
}

# tmux stores option values verbatim, so a configured '~/...' arrives here
# with a literal tilde. Expand it; leave every other path untouched.
expand_path() {
    local p="$1"
    # shellcheck disable=SC2088  # matching a literal tilde is the point
    case "$p" in
        "~")   echo "$HOME" ;;
        "~/"*) echo "$HOME/${p#"~/"}" ;;
        *)     echo "$p" ;;
    esac
}

# Pick the clock frame from a space-separated frame list (keep in sync
# with tmux-aquarium's helpers.sh — shared animation convention).
glyph_frame() {  # <frames> [now] [seconds-per-frame]
    # shellcheck disable=SC2206  # word-splitting the frames is the point
    local f=($1) now period
    (( ${#f[@]} <= 1 )) && { printf '%s' "$1"; return; }
    now=${2:-$(date +%s)}
    period=${3:-15}
    [[ "$period" =~ ^[0-9]+$ && "$period" -ge 1 ]] || period=15
    printf '%s' "${f[$(( (now / period) % ${#f[@]} ))]}"
}

frame_period() {
    get_tmux_option "@aquarium_frame_seconds" "$(get_tmux_option "status-interval" "15")"
}

# Extract the bg=... value from a comma-separated style string, if any.
style_bg() {
    local s="$1" p out=""
    for p in ${s//,/ }; do
        [[ "$p" == bg=* ]] && out=${p#bg=}
    done
    printf '%s' "$out"
}

# Keep in sync with tmux-aquarium's helpers.sh.
san() { printf '%s' "${1//[^a-zA-Z0-9_.-]/_}"; }

# Sparkline ring chars: digits 0-7 are activity levels; letters a-h are
# the same levels flagged as a TURN TICK (an answer landed that tick) —
# tmux-aquarium's watcher writes them, sparks render them as ✓.
spark_val() {  # ring char -> activity level 0-7
    case "$1" in
        [0-7]) printf '%s' "$1" ;;
        a) printf 0 ;; b) printf 1 ;; c) printf 2 ;; d) printf 3 ;;
        e) printf 4 ;; f) printf 5 ;; g) printf 6 ;; h) printf 7 ;;
        *) printf 0 ;;
    esac
}
