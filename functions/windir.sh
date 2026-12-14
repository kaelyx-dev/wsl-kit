# Open a WSL path in Windows File Explorer.
_wsl_kit_explorer_exe() {
    local candidate

    if [ -n "${WSL_KIT_EXPLORER_EXE:-}" ]; then
        [ -x "$WSL_KIT_EXPLORER_EXE" ] || return 1
        printf '%s\n' "$WSL_KIT_EXPLORER_EXE"
        return 0
    fi

    for candidate in \
        "/mnt/c/Windows/explorer.exe" \
        "$(command -v explorer.exe 2>/dev/null)"
    do
        if [ -n "$candidate" ] && [ -x "$candidate" ]; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done

    return 1
}

_wsl_kit_windir_resolve() {
    local target="$1" dir base

    if [ -d "$target" ]; then
        (cd "$target" >/dev/null 2>&1 && pwd) && return 0
        return 1
    fi

    if [ -e "$target" ] || [ -L "$target" ]; then
        # A file keeps its own name, so only the directory part is resolved.
        # Doing it this way also leaves a dangling symlink selectable.
        dir="$(dirname -- "$target")"
        base="$(basename -- "$target")"
        dir="$(cd "$dir" >/dev/null 2>&1 && pwd)" || return 1
        case "$dir" in
            */) printf '%s%s\n' "$dir" "$base" ;;
            *) printf '%s/%s\n' "$dir" "$base" ;;
        esac
        return 0
    fi

    return 1
}

_wsl_kit_windir_win_path() {
    local target="$1" converted rest

    converted="$(wsl_kit_samba_win_path "$target" 2>/dev/null)"
    if [ -n "$converted" ]; then
        printf '%s\n' "$converted"
        return 0
    fi

    if does_command_exist wslpath; then
        converted="$(wslpath -w "$target" 2>/dev/null)"
        if [ -n "$converted" ]; then
            printf '%s\n' "$converted"
            return 0
        fi
    fi

    [ -n "${WSL_DISTRO_NAME:-}" ] || return 1

    rest="${target#/}"
    printf '%s\n' "\\\\wsl.localhost\\$WSL_DISTRO_NAME\\$(printf '%s' "$rest" | tr '/' '\\')"
}

windir() {
    case "${1:-}" in
        -h|--help)
            wsl_echo "Usage: windir [<directory> | <file>]"
            wsl_echo "  windir                opens the current directory"
            wsl_echo "  windir ../notes       opens that directory"
            wsl_echo "  windir README.md      opens its directory with the file selected"
            return 0
            ;;
    esac

    if ! is_wsl; then
        wsl_echo "windir: only available inside WSL." >&2
        return 1
    fi

    local explorer target win_path

    if ! explorer="$(_wsl_kit_explorer_exe)"; then
        wsl_echo "windir: explorer.exe not found. Set WSL_KIT_EXPLORER_EXE to its path." >&2
        return 127
    fi

    if ! target="$(_wsl_kit_windir_resolve "${1:-$PWD}")"; then
        wsl_echo "windir: no such file or directory: ${1:-$PWD}" >&2
        return 1
    fi

    if ! win_path="$(_wsl_kit_windir_win_path "$target")"; then
        wsl_echo "windir: could not work out the Windows path for $target" >&2
        return 1
    fi

    if [ -d "$target" ]; then
        wsl_echo "Opening $win_path"
        "$explorer" "$win_path" >/dev/null 2>&1
    else
        wsl_echo "Selecting $win_path"
        "$explorer" "/select,$win_path" >/dev/null 2>&1
    fi

    return 0
}
