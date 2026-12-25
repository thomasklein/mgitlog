#!/usr/bin/env bats
# Who made a commit? --mine, --agents and co-authors

load helper

claude="Co-Authored-By: Claude Opus 5.6 (1M context) <noreply@anthropic.com>"

# Only the messages and names of the list
lines_of() {
    sed -E 's/^.{16}  [^ ]+ +[0-9a-f]+  //' <<<"$output"
}

#--- --mine --------------------------------------------------------------------

@test "mine: finds all names and addresses of the user in all repositories" {
    commit work "as jane" 2026-01-01
    git -C work config user.email "123+jane-work@users.noreply.github.com"
    commit work "at work" 2026-01-02
    git -C work config user.name "J. Doe (Work)"
    commit work "with another name" 2026-01-03
    # in repositories where neither the address nor the name is set
    commit private "an old address" 2026-01-04 --author="Jane <jane@old-job.example.com>"
    commit private "an old name" 2026-01-05 --author="Jay <jane@example.com>"
    commit private "by mary-jane" 2026-01-06 --author="Mary <mary-jane@example.com>"
    commit private "by jane2" 2026-01-07 --author="Jane Smith <janeQexample.com@example.com>"
    for option in --no-merges -E -P -F -i -cfixed; do
        [[ $option != -cfixed ]] || git config --global grep.patternType fixed
        option=${option/-cfixed/--no-merges}
        run --separate-stderr mgitlog --mine --format=%s "$option"
        [ "$status" -eq 0 ]
        [ "$(sed -E 's/^.{16}  [^ ]+ +//' <<<"$output")" = "an old name
an old address
with another name
at work
as jane" ]
    done
    run mgitlog --each --mine --titles never --format=%s
    [[ $output == *"as jane"* && $output != *"by "* ]] || false
}

@test "mine: shows which address it was, but only if the user has several" {
    commit work "feat: one" 2026-01-01
    commit work "feat: two" 2026-01-02 -m "$claude"
    run --separate-stderr mgitlog --mine
    [ "$(lines_of)" = "feat: two  (+ Claude Opus 5.6)
feat: one" ]
    git -C work config user.email "123+jane-work@users.noreply.github.com"
    commit work "feat: three" 2026-01-03 -m "$claude"
    run --separate-stderr mgitlog --mine
    [ "$(lines_of)" = "feat: three  (jane-work + Claude Opus 5.6)
feat: two  (jane@example.com + Claude Opus 5.6)
feat: one  (jane@example.com)" ]
    run mgitlog --summary --mine
    [[ ${lines[1]} == *"  jane-work, jane@example.com" ]] || false
}

@test "mine: finds old names, and new ones that come from a .mailmap" {
    commit app "feat: old" 2026-01-01 --author="J. Miller <miller@example.com>"
    commit app "feat: new" 2026-01-02
    echo "Jane <jane@example.com> <miller@example.com>" >"$HOME/mailmap"
    git config --global mailmap.file "$HOME/mailmap"
    run --separate-stderr mgitlog --mine
    [ "$(lines_of)" = "feat: new
feat: old" ]
    echo "Jane Smith <smith@example.com> <jane@example.com>" >app/.mailmap
    run --separate-stderr mgitlog --mine
    [ "$(lines_of)" = "feat: new  (smith@example.com)
feat: old  (jane@example.com)" ]
}

@test "mine: finds the user, not the agent that runs mgitlog" {
    commit api "feat: by jane" 2026-01-01
    export GIT_AUTHOR_NAME=Claude GIT_AUTHOR_EMAIL=noreply@anthropic.com
    commit api "feat: by claude" 2026-01-02
    run --separate-stderr mgitlog --mine
    [ "$(lines_of)" = "feat: by jane" ]
    # some people set their own name like this
    export GIT_AUTHOR_NAME="Jane Doe" GIT_AUTHOR_EMAIL=doe@example.com
    commit api "feat: by jane doe" 2026-01-03
    run --separate-stderr mgitlog --mine
    [ "$(lines_of)" = "feat: by jane doe  (doe@example.com)
feat: by jane  (jane@example.com)" ]
}

@test "mine: works without an email address, because git makes one up" {
    git config --global --unset user.email
    commit api "feat: api" now --author="Jane <x@example.com>"
    run --separate-stderr mgitlog --mine
    [ "$status" -eq 0 ]
    [[ $output == *"  feat: api"* ]] || false
}

@test "mine: says so when git doesn't know the user" {
    commit api "feat: api"
    git config --global --remove-section user
    git config --global user.useConfigOnly true
    run mgitlog --mine
    [ "$status" -eq 1 ]
    [ "$output" = 'mgitlog: --mine needs your name, set it with: git config --global user.name "Your Name"' ]
}

#--- agents --------------------------------------------------------------------

@test "agents: --agents shows what they made or helped with" {
    commit api "feat: by jane" 2026-01-01
    commit api "feat: with claude" 2026-01-02 -m "$claude"
    commit api "feat: with codex" 2026-01-03 -m "Text." -m "Co-authored-by: Codex <noreply@openai.com>"
    commit web "feat: by copilot" 2026-01-04 --author="copilot-swe-agent[bot] <1+Copilot@users.noreply.github.com>" -m "Co-authored-by: Jane <jane@example.com>"
    commit web "feat: with cursor" 2026-01-05 -m "Co-authored-by: Cursor <cursoragent@cursor.com>"
    run --separate-stderr mgitlog --agents
    [ "$status" -eq 0 ]
    [ "$(lines_of)" = "feat: with cursor  (Jane + Cursor)
feat: by copilot  (copilot-swe-agent[bot] + Jane)
feat: with codex  (Jane + Codex)
feat: with claude  (Jane + Claude Opus 5.6)" ]
    run --separate-stderr mgitlog --mine --agents
    [ "${#lines[@]}" -eq 3 ]
    [ "$(mgitlog --json --agents | jq length)" -eq 4 ]
    run mgitlog --summary --agents
    [[ ${lines[0]} == *"  AGENTS" ]] || false
    [[ ${lines[1]} == "web         2  "*"  Cursor, copilot-swe-agent[bot]" ]] || false
    [[ ${lines[2]} == "api         2  "*"  Codex, Claude Opus 5.6" ]] || false
}

@test "agents: finds the signature anywhere in the message, for example after a squash" {
    commit api "feat: search" 2026-01-01 -m "$claude" -m "fix typo" -m "$claude" -m "Refs: #12"
    commit web "Squashed commit" 2026-01-02 -m "commit 1234567

    feat: map

    Co-authored-by: Codex <noreply@openai.com>"
    run --separate-stderr mgitlog --agents
    [ "$(lines_of)" = "Squashed commit  (Jane + Codex)
feat: search  (Jane + Claude Opus 5.6)" ]
    [ "$(mgitlog --json | jq -c '.[1].co_authors')" = '[{"name":"Claude Opus 5.6 (1M context)","email":"noreply@anthropic.com"}]' ]
    run mgitlog --summary --agents
    [[ ${lines[1]} == "web         1  "*"  Codex" ]] || false
}

@test "agents: people with a similar name are not agents" {
    commit api "1" 2026-01-01 --author="Claude Monet <claude@example.com>"
    commit api "2" 2026-01-02 --author="Haider Ali <haider@example.com>"
    commit api "3" 2026-01-03 -m "Co-authored-by: Devin Cline <devin.cline@example.com>"
    commit api "4: ask Claude, Codex and noreply@anthropic.com" 2026-01-04
    commit api "5" 2026-01-05 --author="renovate[bot] <29139614+renovate[bot]@users.noreply.github.com>"
    commit api "6" 2026-01-06 --author="Alex Kim <alex@codexter.example.com>"
    commit api "7" 2026-01-07 --author="Sam Lee <sam@copilotkit.example.com>"
    commit api "8" 2026-01-08 --author="Devin Aiken <devin-aiken@users.noreply.github.com>"
    commit api "9" 2026-01-09 --author="Googler <noreply@google.com>" # in projects of Google
    git config --global mgitlog.agent ""
    run --separate-stderr mgitlog --agents
    [ -z "$output" ]
}

@test "agents: -n counts agent commits, although git doesn't know them" {
    commit api "old" 2026-01-01 -m "$claude"
    for i in 1 2 3; do commit api "$i" "2026-01-0$((i + 1))"; done
    run --separate-stderr mgitlog --agents -n 1
    [[ $output == *"  old  (Jane + Claude Opus 5.6)" ]] || false
    commit api "new" 2026-01-09 -m "$claude"
    run mgitlog --summary --agents -n 1
    [[ ${lines[1]} == "api         1  "* ]] || false
}

@test "agents: git config mgitlog.agent adds more" {
    commit api "feat: api" 2026-01-01 --author="Our Helper <Helper@example.com>"
    commit api "feat: with aider" 2026-01-02 --author="Jane (aider) <jane@example.com>"
    git config --global mgitlog.agent "helper@example.com"
    run --separate-stderr mgitlog --agents
    [ "$(lines_of)" = "feat: with aider  (Jane (aider))
feat: api  (Our Helper)" ]
}

@test "agents: says where --agents doesn't work" {
    commit api "feat: api"
    for mode in --each --stale=1d; do
        run mgitlog "$mode" --agents
        [ "$status" -eq 1 ]
        [ "$output" = "mgitlog: --agents doesn't work with ${mode%=1d}" ]
    done
}

#--- co-authors ----------------------------------------------------------------

@test "co-authors: each one once, and not too many" {
    commit api "feat: squashed" 2026-01-01 -m "* one
* two" -m "Co-authored-by: jane <jane@work.example.com>
Co-authored-by: Tom <tom@example.com>
Co-authored-by: Tom <tom@work.example.com>
Co-authored-by: Ann <ann@example.com>"
    run --separate-stderr mgitlog
    [ "$(lines_of)" = "feat: squashed  (Jane + Tom + Ann)" ]
    commit web "feat: many" 2026-01-02 -m "Co-authored-by: A <a@example.com>
Co-authored-by: B <b@example.com>
Co-authored-by: C <c@example.com>
Co-authored-by: D <d@example.com>
Co-authored-by: E <e@example.com>"
    run --separate-stderr mgitlog -n 1 --stat
    [ "$(lines_of)" = "feat: many  (Jane + A + B + C + 2 more)" ]
    [ "$(mgitlog --json | jq -c '.[1].co_authors[1]')" = '{"name":"Tom","email":"tom@example.com"}' ]
}
