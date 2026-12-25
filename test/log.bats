#!/usr/bin/env bats
# The normal log of each repository, and how options are read

load helper

@test "prints the log of each repository below its name" {
    commit api "feat: api"
    commit web "feat: web"
    run mgitlog --format=%s
    [ "$status" -eq 0 ]
    [ "$output" = "api [$PWD/api]
----------------------------------------

feat: api

web [$PWD/web]
----------------------------------------

feat: web" ]
}

@test "--mheader: titles for all repositories, for those with commits, or none" {
    commit api "feat: api"
    commit web "docs: web"
    run mgitlog --grep=feat
    [[ $output == *"api ["* && $output != *"web ["* ]] || false
    run mgitlog --mheader always --grep=feat
    [[ $output == *"api ["* && $output == *"web ["* ]] || false
    run mgitlog --mheader=never --format=%s --grep=feat
    [ "$output" = "feat: api" ]
}

@test "keeps the order of the repositories, although they are read in parallel" {
    for i in $(seq 10 45); do commit "repo$i" "feat: $i"; done
    run mgitlog --mheader never --format=%s
    [ "$(grep -c feat <<<"$output")" -eq 36 ]
    [ "$(grep feat <<<"$output")" = "$(grep feat <<<"$output" | sort)" ]
}

@test "passes all options of git log on, also --merges and --max-count" {
    commit api "feat: one" 2026-01-01
    git -C api switch -q -c topic
    commit api "feat: two" 2026-01-02
    git -C api switch -q main
    git -C api merge -q --no-ff -m "merge: topic" topic
    run mgitlog --mheader never --format=%s --merges
    [ "$output" = "merge: topic" ]
    run mgitlog --mheader never --format=%s --no-merges --max-count=1
    [ "$output" = "feat: two" ]
}

@test "the order of the options doesn't matter" {
    commit api "feat: api" 2026-01-02
    run --separate-stderr mgitlog --since=2026-01-01 --mtimeline --mroot . --author Jane
    [ "$status" -eq 0 ]
    [[ $output == "2026-01-02 "*"  api  "*"  feat: api  (Jane)" ]] || false
}

@test "everything after -- is a path" {
    commit api "feat: api"
    touch api/--mtimeline
    git -C api add -A
    commit api "feat: strange file"
    run mgitlog --mheader never --format=%s -- --mtimeline
    [ "$output" = "feat: strange file" ]
}

@test "prints commit messages as they are" {
    commit api 'fix: C:\path, \n and 100%'
    run mgitlog --format=%s
    [[ $output == *'fix: C:\path, \n and 100%'* ]] || false
    run mgitlog --mtimeline
    [[ $output == *'fix: C:\path, \n and 100%'* ]] || false
}

@test "a repository without commits is not a problem" {
    commit api "feat: api"
    git init -q new
    for mode in --oneline --mtimeline --mjson --msummary; do
        run --separate-stderr mgitlog "$mode"
        [ "$status" -eq 0 ]
        [[ -z $stderr || $stderr == "mgitlog: 1 commit in 2 repositories "* ]] || false
        [[ $output == *api* ]] || false
    done
}

@test "reports a wrong git option once, in every mode" {
    commit api "feat: api"
    commit web "feat: web"
    for mode in --oneline --mtimeline --mjson --msummary --mstale=1d; do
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
    run --separate-stderr mgitlog --mtimeline topic
    [ "$status" -eq 1 ]
    [[ $output == *"  web  "*"  feat: web  (Jane)" ]] || false
    [[ $stderr == "mgitlog: skipped api, x1, x2, x3, x4 and 2 more: "*"'topic'"* ]] || false
}

@test "explains wrong options" {
    commit api "feat: api"
    run mgitlog --mjson --msummary
    [ "$status" -eq 1 ]
    [ "$output" = "mgitlog: use only one of --mtimeline, --mjson, --msummary and --mstale" ]
    run mgitlog --mroot
    [ "$status" -eq 1 ]
    [[ $output == "mgitlog: --mroot needs a value"* ]] || false
    run mgitlog --mscandepth deep
    [ "$status" -eq 1 ]
    [[ $output == *"needs a number, not 'deep'" ]] || false
    run mgitlog --mtimeline -n
    [ "$output" = "mgitlog: -n needs a number, not ''" ]
    run mgitlog --mheader=foo
    [ "$status" -eq 1 ]
    [ "$output" = "mgitlog: --mheader needs auto, always or never" ]
    run mgitlog --mparallelize 4
    [ "$status" -eq 1 ]
    [[ $output == *"always read in parallel now" ]] || false
}

@test "says so when there are no matching commits" {
    commit api "feat: api"
    for mode in --oneline --mtimeline; do
        run --separate-stderr mgitlog "$mode" --author=nobody
        [ "$status" -eq 0 ]
        [ -z "$output" ]
        [ "$stderr" = "mgitlog: no matching commits in 1 repository below $PWD (3 folder levels searched)" ]
    done
}

@test "the timeline says what was searched, but not in the list itself" {
    commit api "feat: api"
    commit web "feat: web"
    commit web "docs: web"
    run --separate-stderr mgitlog --mroot . --mscandepth 1 --mtimeline
    [ "${#lines[@]}" -eq 3 ]
    [ "$stderr" = "mgitlog: 3 commits in 2 repositories below $PWD (1 folder level searched)" ]
    run --separate-stderr mgitlog --mjson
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
        [[ -z $stderr || $stderr == "mgitlog: "*" in 2 repositories below $HOME/projects (3 folder levels searched)" ]] || false
        count=$((count + 1))
    done < <({ cat "$BATS_TEST_DIRNAME/../README.md"; mgitlog --help; } |
        grep -oE '`mgitlog -[^`]+`|^ *mgitlog -.*' | tr -d '`' | sort -u)
    [ "$count" -ge 14 ]
}

@test "leaves no temporary files behind, also when the reader stops early" {
    commit api "feat: one"
    commit web "feat: two"
    export TMPDIR="$BATS_TEST_TMPDIR/tmp"
    mkdir "$TMPDIR"
    mgitlog --mtimeline
    run bash -c "'$BATS_TEST_DIRNAME/../mgitlog.sh' | head -n 1"
    [ "$output" = "api [$PWD/api]" ]
    [ -z "$(ls "$TMPDIR")" ]
}
