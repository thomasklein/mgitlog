#!/usr/bin/env bats
# --each, the normal log of each repository, and how options are read

load helper

@test "prints the log of each repository below its name" {
    commit api "feat: api"
    commit web "feat: web"
    run mgitlog --each --format=%s
    [ "$status" -eq 0 ]
    [ "$output" = "api [$PWD/api]
----------------------------------------

feat: api

web [$PWD/web]
----------------------------------------

feat: web" ]
}

@test "--titles: titles for all repositories, for those with commits, or none" {
    commit api "feat: api"
    commit web "docs: web"
    run mgitlog --each --grep=feat
    [[ $output == *"api ["* && $output != *"web ["* ]] || false
    run mgitlog --each --titles always --grep=feat
    [[ $output == *"api ["* && $output == *"web ["* ]] || false
    run mgitlog --each --titles=never --format=%s --grep=feat
    [ "$output" = "feat: api" ]
}

@test "keeps the order of the repositories, although they are read in parallel" {
    for i in $(seq 10 45); do commit "repo$i" "feat: $i"; done
    run mgitlog --each --titles never --format=%s
    [ "$(grep -c feat <<<"$output")" -eq 36 ]
    [ "$(grep feat <<<"$output")" = "$(grep feat <<<"$output" | sort)" ]
}

@test "passes all options of git log on, also --merges and --max-count" {
    commit api "feat: one" 2026-01-01
    git -C api switch -q -c topic
    commit api "feat: two" 2026-01-02
    git -C api switch -q main
    git -C api merge -q --no-ff -m "merge: topic" topic
    run mgitlog --each --titles never --format=%s --merges
    [ "$output" = "merge: topic" ]
    run mgitlog --each --titles never --format=%s --no-merges --max-count=1
    [ "$output" = "feat: two" ]
}

@test "the order of the options doesn't matter" {
    commit api "feat: api" 2026-01-02
    run --separate-stderr mgitlog --since=2026-01-01 --stat --in . --author Jane
    [ "$status" -eq 0 ]
    [[ $output == "2026-01-02 "*"  api  "*"  feat: api  (Jane)" ]] || false
}

@test "everything after -- is a path" {
    commit api "feat: api"
    touch api/--json
    git -C api add -A
    commit api "feat: strange file"
    run mgitlog --each --titles never --format=%s -- --json
    [ "$output" = "feat: strange file" ]
}

@test "the value of a git log option can look like one of ours" {
    commit api "feat: add --json"
    commit web "feat: web"
    run --separate-stderr mgitlog --grep --json
    [ "${#lines[@]}" -eq 1 ]
    [[ $output == *"  api  "*"  feat: add --json  (Jane)" ]] || false
}

@test "prints commit messages as they are" {
    commit api 'fix: C:\path, \n and 100%'
    run mgitlog --each --format=%s
    [[ $output == *'fix: C:\path, \n and 100%'* ]] || false
    run mgitlog
    [[ $output == *'fix: C:\path, \n and 100%'* ]] || false
}

@test "a repository without commits is not a problem" {
    commit api "feat: api"
    git init -q new
    for mode in --each --oneline --json --summary; do
        run --separate-stderr mgitlog "$mode"
        [ "$status" -eq 0 ]
        [[ -z $stderr || $stderr == "mgitlog: 1 commit, searched 2 repositories "* ]] || false
        [[ $output == *api* ]] || false
    done
}

@test "reports a wrong git option once, in every mode" {
    commit api "feat: api"
    commit web "feat: web"
    for mode in --each --oneline --json --summary --stale=1d; do
        run mgitlog "$mode" --sinc=yesterday
        [ "$status" -eq 1 ]
        [ "$output" = "mgitlog: unrecognized argument: --sinc=yesterday" ]
    done
}

@test "skips repositories that don't know a branch, and says which ones" {
    commit api "feat: api"
    commit web "feat: web"
    git -C web branch topic
    for i in 1 2 3 4 5 6; do commit "x$i" "feat: $i"; done
    run --separate-stderr mgitlog topic
    [ "$status" -eq 1 ]
    [[ $output == *"  web  "*"  feat: web  (Jane)" ]] || false
    [[ $stderr == "mgitlog: skipped api, x1, x2, x3, x4 and 2 more: "*"'topic'"* ]] || false
}

@test "explains wrong options" {
    commit api "feat: api"
    run mgitlog --json --summary
    [ "$status" -eq 1 ]
    [ "$output" = "mgitlog: use only one of --summary, --stale, --json and --each" ]
    run mgitlog --in
    [ "$status" -eq 1 ]
    [[ $output == "mgitlog: --in needs a value"* ]] || false
    run mgitlog --depth deep
    [ "$status" -eq 1 ]
    [[ $output == *"needs a number, not 'deep'" ]] || false
    run mgitlog -n
    [ "$output" = "mgitlog: -n needs a number, not ''" ]
    run mgitlog --titles=foo
    [ "$status" -eq 1 ]
    [ "$output" = "mgitlog: --titles needs auto, always or never" ]
    # the names before version 2
    for option in --mtimeline --mjson --mroot=. --mparallelize; do
        run mgitlog "$option"
        [ "$status" -eq 1 ]
        [ "$output" = "mgitlog: ${option%=.} has a new name or is gone, see mgitlog --help" ]
    done
}

@test "says so when there are no matching commits" {
    commit api "feat: api"
    for mode in --each --oneline; do
        run --separate-stderr mgitlog "$mode" --author=nobody
        [ "$status" -eq 0 ]
        [ -z "$output" ]
        [ "$stderr" = "mgitlog: no matching commits, searched 1 repository below $PWD (3 folder levels), use --in for other folders" ]
    done
}

@test "says what was searched, but not in the list itself" {
    commit api "feat: api"
    commit web "feat: web"
    commit web "docs: web"
    run --separate-stderr mgitlog --in . --depth 1
    [ "${#lines[@]}" -eq 3 ]
    [ "$stderr" = "mgitlog: 3 commits, searched 2 repositories below $PWD (1 folder level)" ]
    run --separate-stderr mgitlog --json
    [ -z "$stderr" ]
}

@test "never writes into the repositories" {
    commit api "feat: api"
    for option in "--output=file" "--output file"; do
        run mgitlog --oneline $option
        [ "$status" -eq 1 ]
        [[ $output == "mgitlog: --output"*" would write into every repository, use > FILE instead" ]] || false
    done
    [ ! -e api/file ]
}

@test "--help and --version" {
    run mgitlog --help
    [ "$status" -eq 0 ]
    [[ $output == "Usage: mgitlog "* ]] || false
    [ -z "$(grep -E '.{81}' <<<"$output")" ] # fits into every terminal
    run mgitlog --version
    [ "$status" -eq 0 ]
    # the newest entry in the changelog is about this version
    [ "$(grep -m 1 '^## ' "$BATS_TEST_DIRNAME/../CHANGELOG.md" | cut -d ' ' -f 2)" = "$output" ]
}

@test "all examples in the README and in --help work" {
    commit api "feat: api"
    commit clients/museum "fix: ticket prices" 2020-04-02
    git config --global mgitlog.root "$HOME/projects"
    mkdir "$HOME/bin"
    ln -s "$(cd "$BATS_TEST_DIRNAME/.." && pwd)/mgitlog.sh" "$HOME/bin/mgitlog"
    PATH="$HOME/bin:$PATH"
    cd /
    count=0
    while IFS= read -r example; do
        run --separate-stderr bash -c "$example"
        echo "$example"
        [ "$status" -eq 0 ]
        [[ -z $stderr || $stderr == "mgitlog: "*", searched 2 repositories below $HOME/projects (3 folder levels)" ]] || false
        count=$((count + 1))
    done < <({ cat "$BATS_TEST_DIRNAME/../README.md"; mgitlog --help; } |
        grep -oE '`mgitlog [^`]+`|^ *mgitlog -.*' | sed -E 's/`//g; s/^ +//; s/ {2,}.*//' | sort -u)
    [ "$count" -ge 15 ]
}

@test "leaves no temporary files behind, also when the reader stops early" {
    commit api "feat: one"
    commit web "feat: two"
    export TMPDIR="$BATS_TEST_TMPDIR/tmp"
    mkdir "$TMPDIR"
    mgitlog
    run bash -c "'$BATS_TEST_DIRNAME/../mgitlog.sh' --each | head -n 1"
    [ "$output" = "api [$PWD/api]" ]
    [ -z "$(ls "$TMPDIR")" ]
}
