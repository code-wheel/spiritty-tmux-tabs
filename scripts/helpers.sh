# shellcheck shell=bash
# Shared helpers for tmux-sessiontabs scripts. Must stay bash-3.2 compatible (macOS).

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

# Pick the clock frame from a space-separated frame list.
glyph_frame() {  # <frames> [now] [seconds-per-frame]
    # shellcheck disable=SC2206  # word-splitting the frames is the point
    local f=($1) now period
    (( ${#f[@]} <= 1 )) && { printf '%s' "$1"; return; }
    now=${2:-$(date +%s)}
    period=${3:-15}
    [[ "$period" =~ ^[0-9]+$ && "$period" -ge 1 ]] || period=15
    printf '%s' "${f[$(( (now / period) % ${#f[@]} ))]}"
}

# Extract the bg=... value from a comma-separated style string, if any.
style_bg() {
    local s="$1" p out=""
    for p in ${s//,/ }; do
        [[ "$p" == bg=* ]] && out=${p#bg=}
    done
    printf '%s' "$out"
}

# Seconds as a short age: 42s, 5m, 3h, 2d.
short_age() {  # <seconds>
    local s="$1"
    if   (( s < 60 ));    then printf '%ss' "$s"
    elif (( s < 3600 ));  then printf '%sm' $(( s / 60 ))
    elif (( s < 86400 )); then printf '%sh' $(( s / 3600 ))
    else                       printf '%sd' $(( s / 86400 ))
    fi
}
