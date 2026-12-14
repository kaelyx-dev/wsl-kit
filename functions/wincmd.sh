: "${WSL_KIT_CMD_FALLBACK_DIR:=C:\\}"

_wsl_kit_cmd_exe() {
    local candidate

    if [ -n "${WSL_KIT_CMD_EXE:-}" ] && [ -x "$WSL_KIT_CMD_EXE" ]; then
        printf '%s\n' "$WSL_KIT_CMD_EXE"
        return 0
    fi

    candidate="/mnt/c/Windows/System32/cmd.exe"
    if [ -x "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    candidate="$(command -v cmd.exe 2>/dev/null)"
    if [ -n "$candidate" ]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    return 1
}

win_path() {
    local target="${1:-$PWD}"
    local converted

    if ! does_command_exist wslpath; then
        return 1
    fi

    converted="$(wslpath -w "$target" 2>/dev/null)" || return 1
    [ -n "$converted" ] || return 1

    printf '%s\n' "$converted"
}

wincmd() {
    local cmd_exe start_dir work_dir

    case "${1:-}" in
        -h|--help)
            wsl_echo "Usage: wincmd [command ...]  (no arguments opens a prompt)"
            return 0
            ;;
    esac

    if ! is_wsl; then
        wsl_echo "wincmd: only available inside WSL." >&2
        return 1
    fi

    if ! cmd_exe="$(_wsl_kit_cmd_exe)"; then
        wsl_echo "wincmd: cmd.exe not found. Set WSL_KIT_CMD_EXE to its path." >&2
        return 127
    fi

    start_dir="$(win_path "$PWD")"
    work_dir="$PWD"
    case "$start_dir" in
        ''|'\\'*)
            start_dir="${WSL_KIT_CMD_FALLBACK_DIR:-C:\\}"
            work_dir="$(wslpath -u "$start_dir" 2>/dev/null)"
            if [ -z "$work_dir" ] || [ ! -d "$work_dir" ]; then
                work_dir="${cmd_exe%/*}"
            fi
            ;;
    esac
    (
        cd "$work_dir" 2>/dev/null || exit 1

        if [ "$#" -eq 0 ]; then
            wsl_echo "Windows prompt in $start_dir. Type 'exit' to return to WSL." >&2
            "$cmd_exe" /k
        else
            "$cmd_exe" /c "$*"
        fi
    )
}

if ! does_command_exist cmd; then
    cmd() {
        wincmd "$@"
    }
fi
