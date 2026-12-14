# Open a workspace or directory in Visual Studio Code.
#
# The editor and any standing switches come from wsl-kit.conf:
#
#   open.vsc_path=/mnt/c/tools/Microsoft VS Code/bin/code
#   open.vsc_args=--disable-gpu
#
# With no argument the current directory is used, unless it holds exactly one
# *.code-workspace file, in which case that workspace is opened instead.

# Open Visual Studio Code.
#
# @param $1   A *.code-workspace file, a directory, or nothing.
# @param $... Any remaining arguments, passed to the editor unchanged.
# @return     Whatever the editor returns, or 1 on a configuration problem.
open() {
    if ! is_wsl; then
        # A sourced function must return. An exit here would close the
        # interactive shell this file was loaded into.
        wsl_echo "open: only available inside WSL." >&2
        return 1
    fi

    case "${1:-}" in
        -h|--help)
            wsl_echo "Usage: open [<workspace>.code-workspace | <directory>] [editor args...]"
            wsl_echo "  open"
            wsl_echo "  open project.code-workspace"
            wsl_echo "  open . --new-window"
            return 0
            ;;
    esac

    local vsc_path vsc_args target found count

    vsc_path="$(wsl_kit_get_conf open.vsc_path)"
    if [ -z "$vsc_path" ]; then
        wsl_echo "open: open.vsc_path is not set in wsl-kit.conf." >&2
        return 1
    fi

    if [ ! -x "$vsc_path" ]; then
        wsl_echo "open: open.vsc_path is not an executable file: $vsc_path" >&2
        wsl_echo "open: a path with spaces needs no backslashes, write it plainly." >&2
        return 1
    fi

    # Absent is fine, so a failed lookup is not an error here.
    vsc_args="$(wsl_kit_get_conf open.vsc_args)" || vsc_args=""

    # A first argument naming a workspace or a directory is the target, and is
    # consumed. Anything else is left in place for the editor, which is what
    # makes "open --new-window" work.
    target=""
    case "${1:-}" in
        *.code-workspace)
            if [ ! -f "$1" ]; then
                wsl_echo "open: no such workspace file: $1" >&2
                return 1
            fi
            target="$1"
            shift
            wsl_echo "Opening workspace: $target"
            ;;
        -*|"")
            ;;
        *)
            if [ -d "$1" ]; then
                target="$1"
                shift
                wsl_echo "Opening directory: $target"
            fi
            ;;
    esac

    if [ -z "$target" ]; then
        # One workspace file is a clear intention. Two or more is not, so the
        # directory is opened and the ambiguity is reported rather than
        # resolved by picking whichever one happened to be listed first.
        count=0
        for found in ./*.code-workspace; do
            [ -e "$found" ] && count=$((count + 1))
        done

        if [ "$count" -eq 1 ]; then
            for found in ./*.code-workspace; do
                target="$found"
            done
            wsl_echo "Found workspace: $target"
        else
            target="."
            if [ "$count" -gt 1 ]; then
                wsl_echo "Found $count workspace files, opening the directory instead."
            else
                wsl_echo "No workspace file here, opening the directory."
            fi
        fi
    fi

    # open.vsc_args holds several switches in one string, so it has to be
    # split on whitespace. Globbing is disabled while that happens, in a
    # subshell, so that a switch containing * cannot turn into filenames and
    # so that the interactive shell never sees the option change.
    local split
    split="$(set -f; set -- $vsc_args; printf '%s\n' "$@")"

    # Whatever is left in "$@" is the user's own arguments, and they must end
    # up after the target. The configured switches and the target are appended
    # first, then the list is rotated by the number of user arguments, which
    # moves them to the back. An array would be plainer, but arrays are
    # indexed differently in bash and zsh and this file is sourced into both.
    local user_count arg first i
    user_count=$#

    while IFS= read -r arg; do
        [ -n "$arg" ] && set -- "$@" "$arg"
    done <<EOF
$split
EOF

    set -- "$@" "$target"

    i=0
    while [ "$i" -lt "$user_count" ]; do
        first="$1"
        shift
        set -- "$@" "$first"
        i=$((i + 1))
    done

    "$vsc_path" "$@"
}
