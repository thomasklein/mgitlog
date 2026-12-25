#!/usr/bin/env bats
# --mjson, --msummary and --mstale

load helper

#--- --mjson -------------------------------------------------------------------

@test "json: has all commits with their details, newest first" {
    commit client/api "feat: old" "2026-01-01T10:00:00Z" -m "Line one.
Line two."
    commit web "feat: new" "2026-06-01T12:00:00+02:00"
    run --separate-stderr mgitlog --mjson
    [ "$status" -eq 0 ]
    [ "$(jq -r '.[].subject' <<<"$output")" = "feat: new
feat: old" ]
    [ "$(jq -c '.[1] | del(.hash)' <<<"$output")" = '{"repo":"client/api","path":"'"$PWD"'/client/api","author":{"name":"Jane","email":"jane@example.com"},"co_authors":[],"author_date":"2026-01-01T10:00:00Z","commit_date":"2026-01-01T10:00:00Z","timestamp":1767261600,"subject":"feat: old","body":"Line one.\nLine two."}' ]
    [ "$(jq -r '.[1].hash' <<<"$output")" = "$(git -C client/api rev-parse HEAD)" ]
}

@test "json: is valid with every kind of commit message" {
    commit api 'fix: "quotes", \n, tabs	and ünï¢ödé 🎉' now -m 'C:\path' -m '{"a": 1}'
    printf 'Latin-1: M\374ller' | git -C api commit -q --allow-empty -F -
    run --separate-stderr mgitlog --mjson
    [ "$status" -eq 0 ]
    [ "$(jq length <<<"$output")" -eq 2 ]
    [ "$(jq -r '.[1].subject' <<<"$output")" = 'fix: "quotes", \n, tabs	and ünï¢ödé 🎉' ]
    [ "$(jq -r '.[1].body' <<<"$output")" = 'C:\path

{"a": 1}' ]
}

@test "json: is an empty list without matching commits" {
    commit api "feat: api"
    run --separate-stderr mgitlog --mjson --author=nobody
    [ "$status" -eq 0 ]
    [ "$output" = "[]" ]
}

@test "json: says that it needs jq" {
    commit api "feat: api"
    mkdir bin
    for tool in bash git cat env; do ln -s "$(command -v $tool)" "bin/$tool"; done
    PATH="$PWD/bin" run mgitlog --mjson
    [ "$status" -eq 1 ]
    [ "$output" = "mgitlog: --mjson needs jq, see https://jqlang.org" ]
}

@test "a path limits every overview" {
    mkdir -p api/src
    git init -q api
    touch api/src/a
    git -C api add -A
    commit api "in src" 2026-01-01
    commit api "not in src" 2026-01-02
    commit web "not in src either" 2026-01-03
    run --separate-stderr mgitlog --mtimeline -- src
    [ "${#lines[@]}" -eq 1 ]
    [[ $output == *"  in src  "* ]] || false
    run mgitlog --mjson --stat -- src
    [ "$(jq -r '.[].subject' <<<"$output")" = "in src" ]
    [ "$(jq -r '.[].body' <<<"$output")" = "" ]
    run mgitlog --msummary --stat -- src
    [ "$(awk '{ print $1, $2 }' <<<"$output")" = "REPO COMMITS
api 1
web 0" ]
}

#--- --msummary ----------------------------------------------------------------

@test "summary: commits, last activity and authors, most recent first" {
    commit api "1" "2001-01-01"
    commit web "1"
    for name in Tom Ann Tom "Doe, Jo" Max; do commit web "$name" now --author="$name <x@example.com>"; done
    git init -q new
    run --separate-stderr mgitlog --msummary
    [ "$status" -eq 0 ]
    [[ ${lines[0]} == "REPO  COMMITS  LAST ACTIVITY  AUTHORS" ]] || false
    [[ ${lines[1]} == "web         6  "*" ago "*" Max, Doe, Jo, Tom +2" ]] || false
    [[ ${lines[2]} == "api         1  "*" years ago"*"  Jane" ]] || false
    [[ ${lines[3]} =~ ^"new         0  -"\ +"-"$ ]] || false
}

@test "summary: works with old author names that are not UTF-8" {
    commit web "1"
    commit docs "1" 2025-01-01
    git init -q legacy
    printf 'commit refs/heads/main\ncommitter J\366rg <j@example.com> 1767225600 +0000\ndata 1\n1' |
        git -C legacy fast-import --quiet
    export LC_ALL=en_US.UTF-8
    run --separate-stderr mgitlog --msummary
    [ "$status" -eq 0 ]
    [ "${#lines[@]}" -eq 4 ]
}

@test "summary: a repository with worktrees is one line, and no commit counts twice" {
    commit app "1"
    git -C app worktree add -q -b topic ../app-topic
    commit app-topic "2"
    run mgitlog --msummary
    [ "${#lines[@]}" -eq 2 ]
    [[ ${lines[1]} == "app         2  "* ]] || false
}

#--- --mstale ------------------------------------------------------------------

@test "stale: lists old and empty repositories, oldest first" {
    commit fresh "1"
    commit old "1" "2020-05-01"
    commit older "1" "2010-05-01"
    git init -q empty
    run --separate-stderr mgitlog --mstale 30d
    [ "$status" -eq 0 ]
    [[ ${lines[0]} == "REPO   LAST COMMIT"*"  DATE" ]] || false
    [[ ${lines[1]} == "empty  no commits "*"  -" ]] || false
    [[ ${lines[2]} == "older  "*" years ago"*"  2010-05-01" ]] || false
    [[ ${lines[3]} == "old    "*" years ago"*"  2020-05-01" ]] || false
    [ "${#lines[@]}" -eq 4 ]
}

@test "stale: tells repositories without commits from those without matching ones" {
    commit api "1" now --author="Tom <tom@example.com>"
    git init -q new
    run mgitlog --mstale 30d --mine
    [[ ${lines[1]} == "api   no matching commits  -" ]] || false
    [[ ${lines[2]} == "new   no commits           -" ]] || false
}

@test "stale: work on any branch counts, also on a fetched one" {
    commit api "1" "2020-05-01"
    git clone -q api api-copy
    git -C api switch -q -c topic
    commit api "2"
    git -C api switch -q main
    git -C api-copy fetch -q
    run mgitlog --mstale 30d
    [ "$output" = "No stale repositories." ]
    run mgitlog --mstale 30d HEAD
    [ "${#lines[@]}" -eq 3 ]
}

@test "stale: understands days, weeks, months and years" {
    commit api "1" "$(($(date +%s) - 45 * 86400)) +0000"
    for duration in 44 44d 6w 1m 08; do
        run mgitlog --mstale "$duration"
        [ "${#lines[@]}" -eq 2 ]
    done
    for duration in 46 46d 7w 2m 1y; do
        run mgitlog --mstale "$duration"
        [ "$output" = "No stale repositories." ]
    done
    run mgitlog --mstale soon
    [ "$status" -eq 1 ]
    [[ $output == *"needs a duration such as 30d, 2w, 6m or 1y, not 'soon'" ]] || false
}
