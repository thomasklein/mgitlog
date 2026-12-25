#!/usr/bin/env bats
# --mtimeline and --mine

load helper

# Only the messages of a timeline
messages() {
    sed -E 's/^.{16}  [^ ]+ +[0-9a-f]+  //; s/  \([^(]*\)$//' <<<"$output"
}

@test "one line per commit, newest first, from all repositories" {
    commit api "feat: oldest" "2026-01-01T10:00:00Z"
    commit website "feat: middle" "2026-03-01T11:30:00+02:00"
    commit api "feat: newest" "2026-06-01T10:00:00Z"
    run mgitlog --mtimeline
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -eq 3 ]
    [[ ${lines[0]} =~ ^"2026-06-01 10:00  api      "[0-9a-f]{7,}"  feat: newest  (Jane)"$ ]] || false
    [[ ${lines[1]} =~ ^"2026-03-01 09:30  website  "[0-9a-f]{7,}"  feat: middle  (Jane)"$ ]] || false
    [[ ${lines[2]} =~ ^"2026-01-01 10:00  api      "[0-9a-f]{7,}"  feat: oldest  (Jane)"$ ]] || false
}

@test "commits from the same second stay in order" {
    for i in 1 2 3 4 5; do commit api "$i" "2026-01-01T10:00:00Z"; done
    run mgitlog --mtimeline
    [ "$(messages | tr -d '\n')" = "54321" ]
}

@test "has the work of all branches and worktrees, each commit once" {
    commit app "on main" 2026-01-01
    git -C app branch topic
    git -C app worktree add -q ../app-topic topic
    commit app-topic "in a worktree" 2026-01-02
    git -C app worktree add -q --detach .claude/worktrees/agent
    commit app/.claude/worktrees/agent "in a worktree without a branch" 2026-01-03
    run mgitlog --mtimeline
    [ "$(messages)" = "in a worktree without a branch
in a worktree
on main" ]
    [ "$(grep -c '  app  ' <<<"$output")" -eq 3 ]
    # with a revision, only that one
    run mgitlog --mtimeline HEAD
    [ "$(messages)" = "on main" ]
    run mgitlog --mtimeline main..topic
    [ "$(messages)" = "in a worktree" ]
}

@test "the value of an option is not mistaken for a branch" {
    commit api "about main" 2026-01-01
    git -C api switch -q -c topic
    echo main >api/file
    git -C api add -A
    commit api "about main too" 2026-01-02
    git -C api switch -q main
    run mgitlog --mtimeline --grep main
    [ "${#lines[@]}" -eq 2 ]
    run mgitlog --mtimeline -S main
    [ "$(messages)" = "about main too" ]
}

@test "finds a worktree without its main repository" {
    commit ../elsewhere/app "on main" 2026-01-01
    git -C ../elsewhere/app worktree add -q -b topic "$PWD/app-topic"
    commit app-topic "in a worktree" 2026-01-02
    run mgitlog --mtimeline
    [ "$(messages)" = "in a worktree
on main" ]
}

@test "a commit in two clones is listed once" {
    commit app "feat: app" 2026-01-01
    git clone -q app app-copy
    commit app-copy "feat: copy" 2026-01-02
    run mgitlog --mtimeline
    [ "${#lines[@]}" -eq 2 ]
    [[ ${lines[0]} == *"  app-copy  "*"feat: copy"* ]] || false
    [[ ${lines[1]} == *"  app       "*"feat: app"* ]] || false
}

@test "-n and --reverse count for the whole list" {
    for i in 1 3 5; do commit api "$i" "2026-01-0$i"; done
    for i in 2 4 6; do commit web "$i" "2026-01-0$i"; done
    for option in "-n 2" "-n2" "-2" "--max-count=2" "--max-count 2"; do
        run mgitlog --mtimeline $option
        [ "$(messages | tr -d '\n')" = "65" ]
    done
    run mgitlog --mtimeline --reverse
    [ "$(messages | tr -d '\n')" = "123456" ]
    run mgitlog --mtimeline --reverse -n 2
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
    run mgitlog --mtimeline --not --remotes
    [ "$(messages)" = "never pushed
in a worktree without a branch
not pushed" ]
    run mgitlog --mtimeline --branches --not --remotes
    [ "$(messages)" = "never pushed
not pushed" ]
    # the same for everything that is not merged
    run mgitlog --mtimeline ^main
    [ "$(messages)" = "in a worktree without a branch" ]
}

@test "works with the formats and diffs of git log" {
    commit api "feat: api" 2026-01-01 -m "First line.
Second line."
    echo hello >api/hello.txt
    git -C api add -A
    commit api "feat: hello" 2026-01-02
    run mgitlog --mtimeline --oneline
    [ "${#lines[@]}" -eq 2 ]
    run mgitlog --mtimeline --format="%an: %s"
    [ "${lines[0]}" = "2026-01-02 00:00  api  Jane: feat: hello" ]
    run mgitlog --mtimeline --pretty=medium
    [[ $output == *"    feat: api"*"    First line."*"    Second line."* ]] || false
    run mgitlog --mtimeline --stat
    [[ $output == *"feat: hello"*" hello.txt | 1 +"*"feat: api"* ]] || false
    run mgitlog --mtimeline --name-only
    [[ $output == *"feat: hello"*"hello.txt"*"feat: api"* ]] || false
    run mgitlog --mtimeline -p --date=short
    [[ $output == "2026-01-02  api  "*"+hello"*"feat: api"* ]] || false
}

@test "says which formats don't work" {
    commit api "feat: api"
    run mgitlog --mtimeline --graph
    [ "$status" -eq 1 ]
    [ "$output" = "mgitlog: --graph only works without --mtimeline" ]
    run mgitlog --mtimeline --pretty=fuller
    [ "$status" -eq 1 ]
    [[ $output == "mgitlog: --pretty=fuller doesn't work with --mtimeline, use "* ]] || false
}

@test "is fast with many commits" {
    git init -q big
    for i in $(seq 1 2000); do
        printf 'commit refs/heads/main\ncommitter J <j@example.com> %d +0000\ndata 9\nmsg\n\nbody\n' $((1700000000 + i))
    done | git -C big fast-import --quiet
    SECONDS=0
    [ "$(mgitlog --mtimeline | wc -l)" -eq 2000 ]
    [ "$SECONDS" -lt 5 ] # it once took 17
}

@test "in a terminal: colours, branch names and the pager of git" {
    command -v python3 >/dev/null || skip "needs python3"
    commit api "feat: api"
    git config --global core.pager "sed 's/^/pager: /'"
    in_terminal() {
        python3 "$BATS_TEST_DIRNAME/terminal.py" "$BATS_TEST_DIRNAME/../mgitlog.sh" "$@"
    }
    export TERM=xterm-256color
    run in_terminal --oneline
    [[ $output == *"pager: "*$'\e['*"main"*"feat: api"* ]] || false
    run in_terminal --mtimeline
    [[ $output == "pager: "*$'\e['*"api"*"feat: api"* ]] || false
    git config --global pager.log false
    run in_terminal --mtimeline
    [[ $output == 2*$'\e['*"feat: api"* && $output != *pager* ]] || false
    # and nothing of that in a pipe
    run mgitlog --mtimeline
    [[ $output != *pager* && $output != *$'\e['* ]] || false
}

#--- --mine --------------------------------------------------------------------

@test "mine: uses the email address of each repository" {
    commit work "as jane"
    git -C work config user.email "123+jane@users.example.com"
    commit work "as 123+jane"
    commit work "by tom" now --author="Tom <tom@example.com>"
    commit work "by mary-jane" now --author="Mary <mary-jane@example.com>"
    commit private "as jane too"
    commit private "by 123+jane" now --author="Other <123+jane@users.example.com>"
    for option in --no-merges -E -P -F; do
        run mgitlog --mtimeline --mine --format=%s "$option"
        [ "$(sed -E 's/^.{16}  [^ ]+ +//' <<<"$output" | sort)" = "as 123+jane
as jane
as jane too" ]
    done
    run mgitlog --mine --mheader never --format=%s
    [[ $output == *"as jane"* && $output != *"by "* ]] || false
}

@test "mine: doesn't repeat your own name in the timeline" {
    commit api "feat: api"
    run mgitlog --mtimeline --mine
    [[ $output == *"  feat: api" ]] || false
}

@test "mine: explains what to do without an email address" {
    commit api "feat: api"
    git config --global --unset user.email
    run mgitlog --mine
    [ "$status" -eq 1 ]
    [[ $output == "mgitlog: --mine needs your email address, set it with: git config"* ]] || false
}
