get_wsl_kit_version() {
    if [ -n "${WSL_KIT_VERSION:-}" ]; then
        printf '%s\n' "$WSL_KIT_VERSION"
        return 0
    fi

    if [ -n "${WSL_KIT_DIR:-}" ] && [ -f "$WSL_KIT_DIR/VERSION" ]; then
        cat "$WSL_KIT_DIR/VERSION"
        return 0
    fi

    printf 'unknown\n'
}

wsl_echo() {
    echo "wsl-kit v$(get_wsl_kit_version) $@"
}

is_wsl() {
    grep -qi microsoft /proc/version 2>/dev/null
}

does_command_exist() {
    command -v "$1" >/dev/null 2>&1
}

command_exists() {
    does_command_exist "$1"
}

silent() {
    "$@" >/dev/null 2>&1
}

wsl_kit_get_conf() {
    local key="$1"
    local file value

    [ -n "$key" ] || return 1

    file="${WSL_KIT_CONF:-${WSL_KIT_DIR:-.}/wsl-kit.conf}"
    [ -f "$file" ] || return 1

    # Last definition wins, which is what a reader of the file would expect
    # after editing a line in rather than editing one out.
    value="$(grep -F "$key=" "$file" 2>/dev/null | grep "^$key=" | tail -n 1)"
    [ -n "$value" ] || return 1

    value="${value#*=}"

    # Trailing whitespace is nearly always an accident, and a trailing space
    # on a path is invisible in an editor and baffling in an error message.
    value="${value%"${value##*[![:space:]]}"}"

    case "$value" in
        '"'*'"') value="${value#\"}"; value="${value%\"}" ;;
        "'"*"'") value="${value#\'}"; value="${value%\'}" ;;
    esac

    [ -n "$value" ] || return 1
    printf '%s\n' "$value"
}

wsl_kit_get_win_exe() {
    local name="$1"
    local candidate

    [ -n "$name" ] || return 1

    candidate="$(command -v "$name" 2>/dev/null)"
    if [ -n "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    for candidate in \
        "/mnt/c/Windows/System32/$name" \
        "/mnt/c/Windows/$name"
    do
        if [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    return 1
}

wsl_kit_get_win_reg_key() {
    local key="$1" name="$2"
    local reg_exe output data pattern

    [ -n "$key" ] && [ -n "$name" ] || return 1

    reg_exe="$(wsl_kit_get_win_exe reg.exe)" || return 1

    if [ "$name" = "/ve" ]; then
        output="$("$reg_exe" query "$key" /ve 2>/dev/null)" || return 1
        pattern='(Default)'
    else
        output="$("$reg_exe" query "$key" /v "$name" 2>/dev/null)" || return 1
        pattern="$name"
    fi

    data="$(
        printf '%s\n' "$output" |
            tr -d '\r' |
            grep -F "    $pattern    " |
            head -n 1 |
            sed -E 's/^.*    REG_[A-Z_]+    //'
    )"

    [ -n "$data" ] || return 1
    printf '%s\n' "$data"
}

wsl_kit_expand_win_path() {
    local path="$1"
    local cmd_exe expanded

    case "$path" in
        *%*) ;;
        *) printf '%s\n' "$path"; return 0 ;;
    esac

    # The path is about to become part of a cmd.exe command line, so anything
    # cmd.exe would read as syntax disqualifies it from being expanded.
    case "$path" in
        *[\&\|\<\>\^\"]*) printf '%s\n' "$path"; return 0 ;;
    esac

    cmd_exe="$(wsl_kit_get_win_exe cmd.exe)" || { printf '%s\n' "$path"; return 0; }

    # cmd.exe cannot sit in a UNC directory, which is what a WSL path looks
    # like from the Windows side, so it is run from the Windows drive instead.
    expanded="$(
        cd /mnt/c 2>/dev/null || cd / || exit
        "$cmd_exe" /c "echo $path" 2>/dev/null | tr -d '\r' | head -n 1
    )"

    [ -n "$expanded" ] || expanded="$path"
    printf '%s\n' "$expanded"
}

# Read every value given for a key, in the order the file lists them.
#
# wsl_kit_get_conf answers with one value because most settings have one.
# A setting that is a list is instead written as a repeated key, one line
# per entry, which keeps the file readable and the parser trivial.
#
# @param $1 The key, for example samba.drive.
# @return   0 and one value per line on stdout, or 1 if the key is absent.
wsl_kit_get_conf_all() {
    local key="$1"
    local file line value found

    [ -n "$key" ] || return 1

    file="${WSL_KIT_CONF:-${WSL_KIT_DIR:-.}/wsl-kit.conf}"
    [ -f "$file" ] || return 1

    found=1

    while IFS= read -r line; do
        value="${line#*=}"

        # Trailing whitespace is invisible in an editor and baffling in an
        # error message, so it is dropped here as it is for a single value.
        value="${value%"${value##*[![:space:]]}"}"

        case "$value" in
            '"'*'"') value="${value#\"}"; value="${value%\"}" ;;
            "'"*"'") value="${value#\'}"; value="${value%\'}" ;;
        esac

        [ -n "$value" ] || continue
        printf '%s\n' "$value"
        found=0
    done <<EOF
$(grep -F "$key=" "$file" 2>/dev/null | grep "^$key=")
EOF

    return "$found"
}

# Translate a WSL path using the network drives mapped in wsl-kit.conf.
#
# Each mapping is a line of the form:
#
#   samba.drive=/var/play=K:
#   samba.drive=/var/php=\\server\share
#
# A share mounted in Windows is reachable by both Explorer and the user's
# Windows programs, whereas the \\wsl.localhost share is a view of this
# distro that only works while WSL is running, so a mapping is preferred
# wherever one applies. The longest matching prefix wins, so a mapping for a
# subdirectory can sit alongside one for its parent.
#
# @param $1 An absolute Linux path.
# @return   0 and the Windows path on stdout, or 1 if no mapping applies.
wsl_kit_samba_win_path() {
    local target="$1"
    local mapping prefix drive rest
    local best_prefix="" best_drive=""

    [ -n "$target" ] || return 1

    while IFS= read -r mapping; do
        [ -n "$mapping" ] || continue

        # The drive is whatever follows the last "=", which leaves a path
        # containing an "=" intact.
        prefix="${mapping%=*}"
        drive="${mapping##*=}"

        [ -n "$prefix" ] && [ -n "$drive" ] || continue
        case "$prefix" in /*) ;; *) continue ;; esac

        # A trailing separator on either side would double up once the two
        # are joined, so both are stored without one.
        prefix="${prefix%/}"
        drive="${drive%\\}"
        drive="${drive%/}"

        case "$target" in
            "$prefix"|"$prefix"/*) ;;
            *) continue ;;
        esac

        if [ "${#prefix}" -gt "${#best_prefix}" ]; then
            best_prefix="$prefix"
            best_drive="$drive"
        fi
    done <<EOF
$(wsl_kit_get_conf_all samba.drive)
EOF

    [ -n "$best_prefix" ] || return 1

    rest="${target#"$best_prefix"}"
    rest="${rest#/}"

    if [ -z "$rest" ]; then
        printf '%s\\\n' "$best_drive"
    else
        printf '%s\\%s\n' "$best_drive" "$(printf '%s' "$rest" | tr '/' '\\')"
    fi
}
