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
# with tmux-shepherd's helpers.sh — shared animation convention).
glyph_frame() {  # <frames> [now]
    # shellcheck disable=SC2206  # word-splitting the frames is the point
    local f=($1) now
    (( ${#f[@]} <= 1 )) && { printf '%s' "$1"; return; }
    now=${2:-$(date +%s)}
    printf '%s' "${f[$(( (now / 15) % ${#f[@]} ))]}"
}
