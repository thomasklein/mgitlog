#!/usr/bin/env bats
# The list of all commits

load helper

# Only the messages of the list
messages() {
    sed -E 's/^.{16}  [^ ]+ +[0-9a-f]+  //; s/  \([^(]*\)$//' <<<"$output"
}

@test "one line per commit, newest first, from all repositories" {
    commit api "feat: oldest" "2026-01-01T10:00:00Z"
    commit website "feat: middle" "2026-03-01T11:30:00+02:00"
    commit api "feat: newest" "2026-06-01T10:00:00Z"
    run --separate-stderr mgitlog
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -eq 3 ]
    [[ ${lines[0]} =~ ^"2026-06-01 10:00  api      "[0-9a-f]{7,}"  feat: newest  (Jane)"$ ]] || false
    [[ ${lines[1]} =~ ^"2026-03-01 09:30  website  "[0-9a-f]{7,}"  feat: middle  (Jane)"$ ]] || false
    [[ ${lines[2]} =~ ^"2026-01-01 10:00  api      "[0-9a-f]{7,}"  feat: oldest  (Jane)"$ ]] || false
}

@test "commits from the same second stay in order" {
    for i in 1 2 3 4 5; do commit api "$i" "2026-01-01T10:00:00Z"; done
    run --separate-stderr mgitlog
    [ "$(messages | tr -d '\n')" = "54321" ]
}

@test "has the work of all branches and worktrees, each commit once" {
    commit app "on main" 2026-01-01
    git -C app branch topic
    git -C app worktree add -q ../app-topic topic
    commit app-topic "in a worktree" 2026-01-02
    git -C app worktree add -q --detach .claude/worktrees/agent
    commit app/.claude/worktrees/agent "in a worktree without a branch" 2026-01-03
    run --separate-stderr mgitlog
    [ "$(messages)" = "in a worktree without a branch
in a worktree
on main" ]
    [ "$(grep -c '  app  ' <<<"$output")" -eq 3 ]
    # with a revision, only that one
    run --separate-stderr mgitlog HEAD
    [ "$(messages)" = "on main" ]
    run --separate-stderr mgitlog main..topic
    [ "$(messages)" = "in a worktree" ]
}

@test "the value of an option is not mistaken for a branch" {
    commit api "about main" 2026-01-01
    git -C api switch -q -c topic
    echo main >api/file
    git -C api add -A
    commit api "about main too" 2026-01-02
    git -C api switch -q main
    run --separate-stderr mgitlog --grep main
    [ "${#lines[@]}" -eq 2 ]
    run --separate-stderr mgitlog -S main
    [ "$(messages)" = "about main too" ]
    # and a branch is still found next to one
    run --separate-stderr mgitlog --date-order --encoding UTF-8 main
    [ "$(messages)" = "about main" ]
    run --separate-stderr mgitlog --glob "refs/heads/m*"
    [ "$(messages)" = "about main" ]
}

@test "finds a single commit, no matter in which repository it is" {
    commit api "feat: api"
    commit web "feat: web"
    commit web "docs: web"
    hash=$(git -C web rev-parse --short HEAD~1)
    run --separate-stderr mgitlog -n 1 "$hash"
    [ "$status" -eq 0 ]
    [ "$(messages)" = "feat: web" ]
    [[ $stderr == "mgitlog: 1 commit, searched 2 repositories "* ]] || false
    run mgitlog 1234567890
    [ "$status" -eq 0 ]
    [[ $output == "mgitlog: no matching commits, searched 2 repositories "* ]] || false
}

@test "finds a worktree without its main repository" {
    commit ../elsewhere/app "on main" 2026-01-01
    git -C ../elsewhere/app worktree add -q -b topic "$PWD/app-topic"
    commit app-topic "in a worktree" 2026-01-02
    run --separate-stderr mgitlog
    [ "$(messages)" = "in a worktree
on main" ]
}

@test "a commit in two clones is listed once" {
    commit app "feat: app" 2026-01-01
    git clone -q app app-copy
    commit app-copy "feat: copy" 2026-01-02
    run --separate-stderr mgitlog
    [ "${#lines[@]}" -eq 2 ]
    [[ ${lines[0]} == *"  app-copy  "*"feat: copy"* ]] || false
    [[ ${lines[1]} == *"  app       "*"feat: app"* ]] || false
}

@test "-n and --reverse count for the whole list" {
    for i in 1 3 5; do commit api "$i" "2026-01-0$i"; done
    for i in 2 4 6; do commit web "$i" "2026-01-0$i"; done
    for option in "-n 2" "-n2" "-2" "--max-count=2" "--max-count 2"; do
        run --separate-stderr mgitlog $option
        [ "$(messages | tr -d '\n')" = "65" ]
    done
    run --separate-stderr mgitlog --reverse
    [ "$(messages | tr -d '\n')" = "123456" ]
    run --separate-stderr mgitlog --reverse -n 2
    [ "$(messages | tr -d '\n')" = "56" ]
}

@test "what is not pushed yet" {
    git init -q --bare "$BATS_TEST_TMPDIR/server.git"
    commit api "pushed"
    git -C api push -q "$BATS_TEST_TMPDIR/server.git" main
    git -C api remote add origin "$BATS_TEST_TMPDIR/server.git"
    git -C api fetch -q
    commit api "not pushed" 2026-01-01
    git -C api worktree add -q --detach ../agent
    commit agent "in a worktree without a branch" 2026-01-02
    commit web "never pushed" 2026-01-03
    run --separate-stderr mgitlog --not --remotes
    [ "$(messages)" = "never pushed
in a worktree without a branch
not pushed" ]
    # --remotes adds the branches of the server
    run --separate-stderr mgitlog --branches --remotes
    [ "$(messages)" = "pushed
never pushed
in a worktree without a branch
not pushed" ]
    # the same for everything that is not merged
    run --separate-stderr mgitlog --not main
    [ "$(messages)" = "in a worktree without a branch" ]
}

@test "works with the formats and diffs of git log" {
    commit api "feat: api" 2026-01-01 -m "First line.
Second line."
    echo hello >api/hello.txt
    git -C api add -A
    commit api "feat: hello" 2026-01-02
    run --separate-stderr mgitlog --oneline
    [ "${#lines[@]}" -eq 2 ]
    run --separate-stderr mgitlog --format="%an: %s"
    [ "${lines[0]}" = "2026-01-02 00:00  api  Jane: feat: hello" ]
    run --separate-stderr mgitlog --pretty=medium
    [[ $output == *"    feat: api"*"    First line."*"    Second line."* ]] || false
    run --separate-stderr mgitlog --stat
    [[ $output == *"feat: hello"*" hello.txt | 1 +"*"feat: api"* ]] || false
    run --separate-stderr mgitlog --stat -p
    [[ ${lines[0]} == *"  feat: hello  (Jane)" ]] || false
    run --separate-stderr mgitlog --name-only
    [[ $output == *"feat: hello"*"hello.txt"*"feat: api"* ]] || false
    run --separate-stderr mgitlog -p --date=short
    [[ $output == "2026-01-02  api  "*"+hello"*"feat: api"* ]] || false
}

@test "says which formats don't work" {
    commit api "feat: api"
    for option in --graph -g -L1,2:hello.txt; do
        run mgitlog "$option"
        [ "$status" -eq 1 ]
        [ "$output" = "mgitlog: $option only works with --each" ]
    done
    run mgitlog --json --pretty=fuller
    [ "$status" -eq 1 ]
    [[ $output == "mgitlog: --pretty=fuller only works with --each, use "* ]] || false
}

@test "is fast with many commits" {
    git init -q big
    for i in $(seq 1 2000); do
        printf 'commit refs/heads/main\ncommitter J <j@example.com> %d +0000\ndata 9\nmsg\n\nbody\n' $((1700000000 + i))
    done | git -C big fast-import --quiet
    SECONDS=0
    [ "$(mgitlog | wc -l)" -eq 2000 ]
    [ "$SECONDS" -lt 5 ] # it once took 17
}

in_terminal() {
    TERM=xterm-256color python3 "$BATS_TEST_DIRNAME/terminal.py" "$BATS_TEST_DIRNAME/../mgitlog.sh" "$@"
}

@test "in a terminal: colours, branch names and the pager of git" {
    commit api "feat: api"
    git config --global core.pager "sed 's/^/pager: /'"
    run in_terminal --each --oneline
    [[ $output == *"pager: "*$'\e['*"main"*"feat: api"* ]] || false
    run in_terminal
    [[ $output == "pager: "*$'\e['*"api"*"feat: api"* ]] || false
    git config --global pager.log false
    run in_terminal
    [[ $output == 2*$'\e['*"feat: api"* && $output != *pager* ]] || false
    # and nothing of that in a pipe
    run --separate-stderr mgitlog
    [[ $output != *pager* && $output != *$'\e['* ]] || false
}

@test "in a terminal: ends without a key if the list is short, like git log" {
    command -v less >/dev/null || skip "needs less"
    commit api "feat: api"
    for mode in --each --oneline --summary; do
        run in_terminal "$mode"
        [ "$status" -eq 0 ] # it once waited forever on macOS
        [[ $output == *api* && $output != *"Waiting for data"* ]] || false
    done
}

@test "in a terminal: a pager that is missing is an error" {
    commit api "feat: api"
    git config --global core.pager not-there
    run -127 in_terminal
    [[ $output == *"not-there"* ]] || false
}

@test "in a terminal: --stat uses the whole width" {
    folder=packages/customer-portal/src/components/checkout/payment-methods/credit-card
    git init -q web
    mkdir -p "web/$folder"
    echo hello >"web/$folder/messages.ts"
    git -C web add -A
    commit web "feat: messages"
    for mode in --each --oneline; do
        run in_terminal "$mode" --stat
        [[ $output == *"$folder/messages.ts"* ]] || false
    done
}
