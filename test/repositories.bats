#!/usr/bin/env bats
# Which repositories does mgitlog find, and what does it call them?

load helper

names() {
    run --separate-stderr mgitlog "$@" --msummary
    output=$(sed 1d <<<"$output" | sed -E 's/  +[0-9]+  .*//' | sort | paste -sd ' ' -)
}

@test "finds repositories up to three folder levels deep" {
    commit one "feat: 1"
    commit client/two "feat: 2"
    commit github.com/jane/three "feat: 3"
    commit a/b/c/four "feat: 4"
    names
    [ "$output" = "client/two github.com/jane/three one" ]
    names --mscandepth 1
    [ "$output" = "one" ]
    names --mscandepth=4
    [ "$output" = "a/b/c/four client/two github.com/jane/three one" ]
}

@test "skips hidden folders, node_modules and everything inside a repository" {
    commit app "feat: app"
    commit app/vendor/lib "feat: lib"
    commit .cache/tool "feat: tool"
    commit node_modules/pkg "feat: pkg"
    names
    [ "$output" = "app" ]
}

@test "a main project with submodules: finds all of them when it is the folder to search" {
    commit company "chore: main project"
    commit company/services/api "feat: api"
    commit company/services/api/vendor/lib "feat: lib"
    names --mroot company
    [ "$output" = "company services/api" ]
    names
    [ "$output" = "company" ]
}

@test "--mexclude only looks at the path below the folder" {
    commit test/projects/api "feat: api"
    commit test/projects/api-test "feat: api-test"
    commit test/projects/old/web "feat: web"
    names --mroot test/projects --mexclude test --mexclude old
    [ "$output" = "api" ]
}

@test "several folders: the names tell repositories apart" {
    commit work/api "feat: 1"
    commit private/api "feat: 2"
    names --mroot work --mroot private
    [ "$output" = "private/api work/api" ]
    commit old/work/api "feat: 3"
    names --mroot work --mroot old/work
    [ "$output" = "old/work/api work/api" ]
    names --mroot . --mroot work --mexclude old
    [ "$output" = "projects/private/api projects/work/api" ]
}

@test "a repository that is found twice is only listed once" {
    commit work/api "feat: 1"
    ln -s work/api link
    ln -s .. work/up
    names
    [ "$(wc -w <<<"$output")" -eq 1 ]
    names --mroot . --mroot work
    [ "$(wc -w <<<"$output")" -eq 1 ]
}

@test "works with spaces, quotes, percent signs and umlauts in folder names" {
    commit "tom's repo" "feat: 1"
    commit 'say "hi" $HOME' "feat: 2"
    commit "100%n" "feat: 3"
    commit "Käse" "feat: 4"
    run --separate-stderr mgitlog --mtimeline
    [ "$status" -eq 0 ]
    [[ $stderr == "mgitlog: 4 commits in 4 repositories "* ]] || false
    [[ $output == *"  tom's repo      "* ]] || false
    [[ $output == *'  say "hi" $HOME  '* ]] || false
    [[ $output == *"  100%n           "* ]] || false
    [[ $output == *"  Käse            "* ]] || false
    [ "$(mgitlog --mjson | jq -r '.[].repo' | sort | head -n 1)" = "100%n" ]
}

@test "uses the folders in the git config, unless --mroot is given" {
    commit api "feat: api"
    commit ../elsewhere/web "feat: web"
    names
    [ "$output" = "api" ]
    git config --global mgitlog.root "~/elsewhere"
    names
    [ "$output" = "web" ]
    names --mroot .
    [ "$output" = "api" ]
}

@test "understands ~ in --mroot=~/projects" {
    commit api "feat: api"
    cd /
    names --mroot='~/projects'
    [ "$output" = "api" ]
}

@test "ignores CDPATH and the variables that git sets in hooks" {
    commit api "feat: api"
    commit web "feat: web"
    mkdir -p ../other/projects
    export CDPATH="$HOME/other" GIT_DIR="$PWD/api/.git" GIT_WORK_TREE="$PWD/api"
    run mgitlog --mroot ../projects --mheader never --format=%s
    [[ $output == *"feat: api"*"feat: web"* ]] || false
}

@test "a folder that is missing is a problem, but the others are still shown" {
    commit work/api "feat: api"
    run --separate-stderr mgitlog --mroot "$HOME/usb-disk" --mroot work --mjson
    [ "$status" -eq 1 ]
    [ "$stderr" = "mgitlog: can't open the folder $HOME/usb-disk" ]
    [ "$(jq -r '.[].repo' <<<"$output")" = "api" ]
}

@test "says so when a folder is missing or has no repositories" {
    run mgitlog --mroot nowhere
    [ "$status" -eq 1 ]
    [ "$output" = "mgitlog: can't open the folder nowhere" ]
    mkdir empty
    run mgitlog --mroot empty --mjson
    [ "$status" -eq 1 ]
    [ "$output" = "mgitlog: no Git repositories below $PWD/empty (3 folder levels searched)" ]
}
