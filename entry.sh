# Entry point for WSL Kit.
#
# This file is sourced by your shell startup file.
# source /path/to/wsl-kit/entry.sh
# or use install.sh to set it up automatically.

if [ -n "${BASH_SOURCE[0]:-}" ]; then
    _wsl_kit_source="${BASH_SOURCE[0]}"
elif [ -n "${ZSH_VERSION:-}" ]; then
    _wsl_kit_source="${(%):-%x}"
else
    echo "WSL Kit: unsupported shell, expected bash or zsh." >&2
    return 1 2>/dev/null || exit 1
fi

WSL_KIT_DIR="$(cd "$(dirname "$_wsl_kit_source")" >/dev/null 2>&1 && pwd)"
unset _wsl_kit_source

if [ -z "$WSL_KIT_DIR" ] || [ ! -d "$WSL_KIT_DIR" ]; then
    echo "WSL Kit: could not resolve its install directory, not loading." >&2
    return 1 2>/dev/null || exit 1
fi

export WSL_KIT_DIR
export WSL_KIT_ALIASES_DIR="$WSL_KIT_DIR/aliases"
export WSL_KIT_UTILITY_DIR="$WSL_KIT_DIR/utility"
export WSL_KIT_FUNCTIONS_DIR="$WSL_KIT_DIR/functions"
export WSL_KIT_VERSION="$(cat "$WSL_KIT_DIR/VERSION" 2>/dev/null || echo "unknown")"
export WSL_KIT_LOADED=true

for _wsl_kit_dir in \
    "$WSL_KIT_UTILITY_DIR" \
    "$WSL_KIT_ALIASES_DIR" \
    "$WSL_KIT_FUNCTIONS_DIR"
do
    [ -d "$_wsl_kit_dir" ] || continue
    for _wsl_kit_file in "$_wsl_kit_dir"/*.sh; do
        [ -e "$_wsl_kit_file" ] && \. "$_wsl_kit_file"
    done
done
unset _wsl_kit_dir _wsl_kit_file

case "$-" in
    *i*) echo "WSL Kit loaded successfully. v$WSL_KIT_VERSION" ;;
esac
