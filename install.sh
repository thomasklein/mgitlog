#!/usr/bin/env bash
#
# Installs mgitlog, or updates it:
#   curl -fsSL https://raw.githubusercontent.com/thomasklein/mgitlog/main/install.sh | bash
#
# It puts one file into ~/.local/bin and changes nothing else. To remove mgitlog,
# delete that file.

set -euo pipefail

SOURCE=https://raw.githubusercontent.com/thomasklein/mgitlog/main/mgitlog.sh
FOLDER=$HOME/.local/bin

fail() {
    printf 'mgitlog: %s\n' "$1" >&2
    exit 1
}

check_git() {
    local version major minor
    version=$(git version 2>/dev/null) || fail "please install Git first, see https://git-scm.com"
    version=${version#git version }
    IFS=. read -r major minor _ <<<"$version"
    ((major > 2 || (major == 2 && minor >= 31))) || fail "it needs Git 2.31 or newer, and this is $version"
}

# Can the shell of the user find the command now?
check_path() {
    local found file
    if found=$(command -v mgitlog); then
        [[ $found -ef $FOLDER/mgitlog ]] ||
            printf '\nBut your shell finds another one first. Please remove it: %s\n' "$found"
        return
    fi
    printf '\nYour shell does not look into that folder yet. Run this, and open a new terminal:\n'
    case ${SHELL-} in
        */fish)
            echo "  fish_add_path ~/.local/bin"
            return
            ;;
        */zsh) file=.zshrc ;;
        */bash) if [[ $OSTYPE == darwin* ]]; then file=.bash_profile; else file=.bashrc; fi ;;
        *) file=.profile ;;
    esac
    echo "  echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/$file"
}

main() {
    local version
    check_git

    # First into a second file, so a problem never damages a version that works
    mkdir -p "$FOLDER"
    new=$(mktemp "$FOLDER/.mgitlog.XXXXXX")
    trap 'rm -f "$new"' EXIT
    curl -fsSL "$SOURCE" >"$new" || fail "could not download $SOURCE"
    version=$(bash "$new" --version 2>/dev/null) || version=""
    [[ $version == [0-9]* ]] || fail "the download is broken, please try again"
    chmod 755 "$new"
    mv -f "$new" "$FOLDER/mgitlog"

    echo "mgitlog $version is now in ~/.local/bin"
    check_path
    if ! git config --global mgitlog.root >/dev/null; then
        printf '\nTell it where your projects are, for example:\n  git config --global mgitlog.root ~/projects\n'
    fi
    printf '\nThen try:\n  mgitlog --mine --since="1 week ago"\n'
}

# This is the last line on purpose: if this script itself arrives only in part,
# nothing happens.
main
