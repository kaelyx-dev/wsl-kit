#!/bin/bash
# Installation script for WSL Kit.
set -euo pipefail

WSL_KIT_DIR="$(dirname "$(realpath "$0")")"
WSL_KIT_INSTALL_LOCATION="${HOME:?HOME is not set}/.wsl-kit"
WSL_KIT_ENTRY="$WSL_KIT_INSTALL_LOCATION/entry.sh"
SOURCE_LINE="source \"$WSL_KIT_ENTRY\""

# Files in the source tree that are not part of an installation.
EXCLUDE=(".git" "install.sh" "wsl-kit.code-workspace")

echo "Starting WSL Kit installation..."
echo "This script will install WSL Kit to your home directory. ($WSL_KIT_INSTALL_LOCATION)."
echo "This script will modify your .bashrc or .zshrc to include WSL Kit."
echo "Press Enter to continue or Ctrl+C to cancel."
read -r

echo "Installing WSL Kit to $WSL_KIT_INSTALL_LOCATION"
echo "WSL Kit source directory: $WSL_KIT_DIR"

if [ "$WSL_KIT_DIR" = "$WSL_KIT_INSTALL_LOCATION" ]; then
    echo "Refusing to install: the source directory is the install directory." >&2
    exit 1
fi

# Check whether an installation already exists. Always confirm before removing
# it, whether or not we can identify the version, because the directory may
# hold work the user does not want deleted.
if [ -d "$WSL_KIT_INSTALL_LOCATION" ]; then
    if [ -f "$WSL_KIT_INSTALL_LOCATION/VERSION" ]; then
        echo "WSL Kit version $(cat "$WSL_KIT_INSTALL_LOCATION/VERSION") is already installed."
    else
        echo "A directory already exists at $WSL_KIT_INSTALL_LOCATION but has no VERSION file."
    fi
    echo "It will be DELETED and replaced. Do you want to continue? (y/N)"
    read -r OVERWRITE
    case "$OVERWRITE" in
        y|Y) ;;
        *) echo "Installation aborted."; exit 0 ;;
    esac
    echo "Removing existing installation at $WSL_KIT_INSTALL_LOCATION"
    rm -rf "$WSL_KIT_INSTALL_LOCATION"
fi

echo "Creating installation directory"
mkdir -p "$WSL_KIT_INSTALL_LOCATION"

# Copy the kit across, including dotfiles, minus the entries in EXCLUDE.
echo "Copying WSL Kit files to the installation directory"
shopt -s dotglob nullglob
for item in "$WSL_KIT_DIR"/*; do
    name="$(basename "$item")"
    skip=false
    for excluded in "${EXCLUDE[@]}"; do
        [ "$name" = "$excluded" ] && skip=true && break
    done
    [ "$skip" = true ] && continue
    cp -r "$item" "$WSL_KIT_INSTALL_LOCATION/"
done
shopt -u dotglob nullglob

if [ ! -f "$WSL_KIT_ENTRY" ]; then
    echo "Installation failed: $WSL_KIT_ENTRY is missing after the copy." >&2
    exit 1
fi

# Add the WSL Kit entry to .bashrc and .zshrc. Track whether we wired up at
# least one shell, so we do not report success having done nothing.
echo "Adding WSL Kit entry to shell configuration files"
WIRED_UP=false
for RC in "$HOME/.bashrc" "$HOME/.zshrc"; do
    [ -f "$RC" ] || continue
    if grep -qxF "$SOURCE_LINE" "$RC"; then
        echo "WSL Kit entry already present in $(basename "$RC")"
    else
        echo "Adding WSL Kit entry to $(basename "$RC")"
        printf '\n# WSL Kit\n%s\n' "$SOURCE_LINE" >> "$RC"
    fi
    WIRED_UP=true
done

if [ "$WIRED_UP" = false ]; then
    echo
    echo "WSL Kit files are installed at $WSL_KIT_INSTALL_LOCATION, but no shell" >&2
    echo "configuration file was found (neither ~/.bashrc nor ~/.zshrc exists)." >&2
    echo "Add this line to your shell startup file by hand:" >&2
    echo >&2
    echo "    $SOURCE_LINE" >&2
    exit 1
fi

echo "WSL Kit installed successfully at $WSL_KIT_INSTALL_LOCATION, please restart your shell to apply changes."
