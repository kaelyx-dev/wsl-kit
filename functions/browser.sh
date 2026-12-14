# Open a URL in the Windows default browser from inside WSL.

: "${WSL_KIT_BROWSER_SCHEME:=http}"

_wsl_kit_browser_progid() {
    local base="HKCU\\Software\\Microsoft\\Windows\\Shell\\Associations\\UrlAssociations"
    local scheme progid

    for scheme in https http; do
        progid="$(wsl_kit_get_win_reg_key "$base\\$scheme\\UserChoice" ProgId 2>/dev/null)"
        if [ -n "$progid" ]; then
            printf '%s\n' "$progid"
            return 0
        fi
    done

    return 1
}

_wsl_kit_browser_name() {
    local progid="$1"
    local name

    name="$(wsl_kit_get_win_reg_key "HKCR\\$progid\\Application" ApplicationName 2>/dev/null)"
    [ -n "$name" ] || name="$(wsl_kit_get_win_reg_key "HKCR\\$progid" /ve 2>/dev/null)"
    [ -n "$name" ] || name="$progid"

    printf '%s\n' "$name"
}

_wsl_kit_browser_resolve() {
    if [ -n "${WSL_KIT_BROWSER_PROGID:-}" ]; then
        return 0
    fi

    local progid command win_exe wsl_exe

    progid="$(_wsl_kit_browser_progid)" || return 1

    WSL_KIT_BROWSER_PROGID="$progid"
    WSL_KIT_BROWSER_NAME="$(_wsl_kit_browser_name "$progid")"
    WSL_KIT_BROWSER_COMMAND=""
    WSL_KIT_BROWSER_EXE=""

    command="$(wsl_kit_get_win_reg_key "HKCR\\$progid\\shell\\open\\command" /ve 2>/dev/null)"
    [ -n "$command" ] || return 0
    WSL_KIT_BROWSER_COMMAND="$command"

    case "$command" in
        '"'*)
            win_exe="${command#\"}"
            win_exe="${win_exe%%\"*}"
            ;;
        *)
            win_exe="${command%% *}"
            ;;
    esac

    win_exe="$(wsl_kit_expand_win_path "$win_exe")"

    if does_command_exist wslpath; then
        wsl_exe="$(wslpath -u "$win_exe" 2>/dev/null)"
        [ -n "$wsl_exe" ] && [ -x "$wsl_exe" ] && WSL_KIT_BROWSER_EXE="$wsl_exe"
    fi

    return 0
}

browser() {
    local verbose=false
    local which_only=false
    local url=""
    local arg

    while [ $# -gt 0 ]; do
        arg="$1"
        case "$arg" in
            -h|--help)
                wsl_echo "Usage: browser [-v|--verbose] [--which] [--refresh] <url>"
                wsl_echo "  browser https://google.com"
                wsl_echo "  browser -v localhost:3000"
                wsl_echo "  browser --which"
                return 0
                ;;
            -v|--verbose)
                verbose=true
                ;;
            --which)
                which_only=true
                ;;
            --refresh)
                unset WSL_KIT_BROWSER_PROGID WSL_KIT_BROWSER_NAME \
                      WSL_KIT_BROWSER_COMMAND WSL_KIT_BROWSER_EXE
                ;;
            --)
                shift
                [ $# -gt 0 ] && url="$1"
                break
                ;;
            -*)
                wsl_echo "browser: unknown option '$arg'." >&2
                return 1
                ;;
            *)
                if [ -n "$url" ]; then
                    wsl_echo "browser: more than one URL given." >&2
                    return 1
                fi
                url="$arg"
                ;;
        esac
        shift
    done

    if ! is_wsl; then
        wsl_echo "browser: only available inside WSL." >&2
        return 1
    fi

    if ! _wsl_kit_browser_resolve; then
        if [ "$which_only" = true ]; then
            wsl_echo "browser: no default browser is set for http or https." >&2
            return 1
        fi
        wsl_echo "browser: could not read the default browser, asking the shell instead." >&2
    fi

    if [ "$which_only" = true ]; then
        wsl_echo "Browser: ${WSL_KIT_BROWSER_NAME:-unknown}"
        wsl_echo "ProgId:  ${WSL_KIT_BROWSER_PROGID:-unknown}"
        wsl_echo "Command: ${WSL_KIT_BROWSER_COMMAND:-unknown}"
        if [ -n "${WSL_KIT_BROWSER_EXE:-}" ]; then
            wsl_echo "Path:    $WSL_KIT_BROWSER_EXE"
        else
            wsl_echo "Path:    none (packaged app, opened through the shell)"
        fi
        return 0
    fi

    if [ -z "$url" ]; then
        wsl_echo "browser: no URL given. Try 'browser --help'." >&2
        return 1
    fi

    case "$url" in
        *[[:cntrl:]]*)
            wsl_echo "browser: the URL contains control characters." >&2
            return 1
            ;;
    esac

    case "$url" in
        *://*|mailto:*|tel:*) ;;
        *) url="$WSL_KIT_BROWSER_SCHEME://$url" ;;
    esac

    if [ "$verbose" = true ]; then
        wsl_echo "Browser: ${WSL_KIT_BROWSER_NAME:-unknown}" >&2
        wsl_echo "Command: ${WSL_KIT_BROWSER_COMMAND:-none}" >&2
        wsl_echo "Opening: $url" >&2
    fi

    if [ -n "${WSL_KIT_BROWSER_EXE:-}" ]; then
        _wsl_kit_browser_launch "$url"
        return $?
    fi

    _wsl_kit_browser_launch_shell "$url"
}

_wsl_kit_browser_launch() {
    local url="$1"
    local rest tokens token

    # Everything after the executable token.
    case "$WSL_KIT_BROWSER_COMMAND" in
        '"'*) rest="${WSL_KIT_BROWSER_COMMAND#*\"*\"}" ;;
        *) rest="${WSL_KIT_BROWSER_COMMAND#* }" ;;
    esac
    [ "$rest" = "$WSL_KIT_BROWSER_COMMAND" ] && rest=""

    tokens="$(set -f; set -- $rest; printf '%s\n' "$@")"

    set --
    local have_placeholder=false
    while IFS= read -r token; do
        [ -n "$token" ] || continue
        case "$token" in
            %1|%L|%l|'%*'|'"%1"'|'"%L"')
                set -- "$@" "$url"
                have_placeholder=true
                ;;
            %[0-9]|%[A-Za-z])
                ;;
            *)
                set -- "$@" "$token"
                ;;
        esac
    done <<EOF
$tokens
EOF

    [ "$have_placeholder" = true ] || set -- "$@" "$url"

    # Detached and fully redirected: the browser must not own this terminal,
    # and must not keep the shell waiting or die with it.
    ( "$WSL_KIT_BROWSER_EXE" "$@" >/dev/null 2>&1 & ) >/dev/null 2>&1
    return 0
}

# Hand the URL to the Windows shell, which picks the handler itself.
#
# Used when the default browser is a packaged app with no executable path, or
# when the registry could not be read at all.
#
# @param $1 The URL, scheme already present.
# @return   0 when something was started, 127 when nothing could be.
_wsl_kit_browser_launch_shell() {
    local url="$1"
    local exe

    if does_command_exist wslview; then
        wslview "$url" >/dev/null 2>&1
        return $?
    fi

    # explorer.exe hands the URL to the registered handler untouched. Its
    # exit code is not meaningful, so it is deliberately not checked.
    if exe="$(wsl_kit_get_win_exe explorer.exe)"; then
        "$exe" "$url" >/dev/null 2>&1
        return 0
    fi

    if exe="$(wsl_kit_get_win_exe powershell.exe)"; then
        "$exe" -NoProfile -NonInteractive -Command \
            'Start-Process -- $args[0]' "$url" >/dev/null 2>&1
        return $?
    fi

    wsl_echo "browser: found no way to reach Windows." >&2
    return 127
}
