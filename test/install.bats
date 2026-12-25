#!/usr/bin/env bats
# The installation: curl -fsSL .../install.sh | bash

load helper

# Run install.sh like in the README, but with a fake curl that takes mgitlog.sh from
# this project. So the tests need no network, and use an empty home folder.
#   installer [FOLDERS FOR THE PATH]
installer() {
    local project fake=$BATS_TEST_TMPDIR/fake
    project=$(cd "$BATS_TEST_DIRNAME/.." && pwd)
    mkdir -p "$fake"
    cat >"$fake/curl" <<EOF
#!/bin/sh
[ "\$*" = "-fsSL https://raw.githubusercontent.com/thomasklein/mgitlog/main/mgitlog.sh" ] || exit 22
${download:-cat "$project/mgitlog.sh"}
EOF
    chmod +x "$fake/curl"
    PATH="$fake:${1:-$HOME/.local/bin:/usr/bin:/bin}" "$BASH" <"${script:-$project/install.sh}"
}

@test "install: puts one file into ~/.local/bin, and it works" {
    commit api "feat: api"
    before=$(find "$HOME" | sort)
    run installer
    [ "$status" -eq 0 ]
    [ "$output" = "mgitlog $(mgitlog --version) is now in ~/.local/bin

Tell it where your projects are, for example:
  git config --global mgitlog.root ~/projects

Then try:
  mgitlog --mine --since=\"1 week ago\"" ]
    [ "$(comm -13 <(echo "$before") <(find "$HOME" | sort))" = "$HOME/.local
$HOME/.local/bin
$HOME/.local/bin/mgitlog" ]
    git config --global mgitlog.root "$HOME/projects"
    cd /
    run --separate-stderr "$HOME/.local/bin/mgitlog" --mine --since="1 week ago"
    [[ $output == *"  feat: api" ]] || false
    # the next time, the folder is known
    run installer
    [[ $output != *"where your projects are"* ]] || false
}

@test "install: the README and the script name the same command" {
    grep -qxF "$(sed -n 's/^#   //p' "$BATS_TEST_DIRNAME/../install.sh")" "$BATS_TEST_DIRNAME/../README.md"
}

@test "install: an update replaces the file, but not a clone behind a link" {
    mkdir -p "$HOME/.local/bin" "$HOME/.mgitlog"
    echo "my clone" >"$HOME/.mgitlog/mgitlog.sh"
    ln -s "$HOME/.mgitlog/mgitlog.sh" "$HOME/.local/bin/mgitlog"
    run installer
    [ "$status" -eq 0 ]
    [ "$("$HOME/.local/bin/mgitlog" --version)" = "$(mgitlog --version)" ]
    [ "$(cat "$HOME/.mgitlog/mgitlog.sh")" = "my clone" ]
}

@test "install: a failed download leaves the old version alone" {
    run installer
    echo "# old" >>"$HOME/.local/bin/mgitlog"
    for download in "exit 22" "echo '<html>Sign in</html>'" "true"; do
        run installer
        echo "$download"
        [ "$status" -eq 1 ]
        [[ $output == "mgitlog: could not download https://"* ||
            $output == "mgitlog: the download is broken, please try again" ]] || false
        [ "$(tail -n 1 "$HOME/.local/bin/mgitlog")" = "# old" ]
        [ "$(ls -A "$HOME/.local/bin")" = mgitlog ]
    done
}

@test "install: does nothing if the script itself arrives only in part" {
    length=$(wc -l <"$BATS_TEST_DIRNAME/../install.sh")
    script=$BATS_TEST_TMPDIR/part
    for ((n = 1; n < length; n++)); do
        head -n "$n" "$BATS_TEST_DIRNAME/../install.sh" >"$script"
        run installer
        echo "after line $n"
        [ ! -e "$HOME/.local" ]
    done
    [ "$n" -gt 50 ]
}

@test "install: says how the shell can find the command" {
    for shell in zsh fish sh; do
        SHELL=/bin/$shell run installer /usr/bin:/bin
        [ "$status" -eq 0 ]
        [[ $output == *"Your shell does not look into that folder yet. "* ]] || false
        case $shell in
            zsh) line="echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.zshrc" ;;
            fish) line="fish_add_path ~/.local/bin" ;;
            sh) line="echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.profile" ;;
        esac
        [[ $output == *$'\n  '"$line"$'\n'* ]] || false
    done
    # and the line for bash works
    SHELL=/bin/bash run installer /usr/bin:/bin
    eval "$(grep '^  echo ' <<<"$output")"
    PATH=/usr/bin:/bin
    # shellcheck disable=SC1090
    source "$HOME"/.bash*
    [ "$(command -v mgitlog)" = mgitlog ] # the function of these tests
    [ "$(type -P mgitlog)" = "$HOME/.local/bin/mgitlog" ]
}

@test "install: tells about another mgitlog that comes first" {
    mkdir "$HOME/old"
    printf '#!/bin/sh\necho 1.0.0\n' >"$HOME/old/mgitlog"
    chmod +x "$HOME/old/mgitlog"
    run installer "$HOME/old:$HOME/.local/bin:/usr/bin:/bin"
    [ "$status" -eq 0 ]
    [[ $output == *"finds another one first. Please remove it: $HOME/old/mgitlog"$'\n'* ]] || false
}

@test "install: needs Git 2.31" {
    mkdir "$HOME/bin"
    for version in "2.30.2" "1.8.3.1" ""; do
        printf '#!/bin/sh\n[ -n "%s" ] && echo "git version %s"\n' "$version" "$version" >"$HOME/bin/git"
        chmod +x "$HOME/bin/git"
        run installer "$HOME/bin:/usr/bin:/bin"
        [ "$status" -eq 1 ]
        [[ $output == "mgitlog: "*"Git"* ]] || false
        [ ! -e "$HOME/.local" ]
    done
    for version in "2.31.0" "2.39.5 (Apple Git-154)" "3.0.0"; do
        printf '#!/bin/sh\n[ "$1" = version ] && echo "git version %s" || /usr/bin/git "$@"\n' "$version" >"$HOME/bin/git"
        run installer "$HOME/bin:/usr/bin:/bin"
        [ "$status" -eq 0 ]
    done
}
