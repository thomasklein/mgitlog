# Shared by all tests. Each test gets an empty folder with a git config of its
# own, so your real repositories and settings are never touched.
#
# A check with [[ ]] needs '|| false' at the end. Without it, the old Bash of macOS
# ignores that it failed, unless it is the last line of a test.

bats_require_minimum_version 1.5.0

setup() {
    HOME="$(cd -P "$BATS_TEST_TMPDIR" && pwd)/home"
    export HOME TZ=UTC
    export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_NOSYSTEM=1
    unset GIT_PAGER PAGER LESS
    mkdir -p "$HOME/projects"
    cd "$HOME/projects" || return 1
    git config --global user.name "Jane"
    git config --global user.email "jane@example.com"
    git config --global init.defaultBranch main
}

mgitlog() {
    "$BATS_TEST_DIRNAME/../mgitlog.sh" "$@"
}

# Add a commit, and create the repository first if it doesn't exist yet.
#   commit FOLDER MESSAGE [DATE or 'now'] [more options for git commit]
commit() {
    local date=${3:-now}
    if [[ $date != now ]]; then
        [[ $date == *[T+]* ]] || date+="T00:00:00Z"
        local -x GIT_AUTHOR_DATE=$date GIT_COMMITTER_DATE=$date
    fi
    [[ -e $1/.git ]] || git init -q "$1"
    git -C "$1" commit -q --allow-empty -m "$2" "${@:4}"
}

# Show the output if a test fails
teardown() {
    [[ -z ${output:-} ]] || printf 'exit code %s, output:\n%s\n' "${status:-}" "$output"
}
