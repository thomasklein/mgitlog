#!/usr/bin/env bash
#
# mgitlog - run 'git log' in all your repositories at once
# https://github.com/thomasklein/mgitlog
#
# Author: Thomas Klein
# License: MIT

set -uo pipefail +o posix

VERSION="2.1.0"

# Without a language setting, for example in cron, Homebrew's Bash sometimes crashes
[[ -n ${LC_ALL-}${LC_CTYPE-}${LANG-} ]] || export LANG=C

# Invisible characters that keep the parts of a commit apart
RS=$'\036' # starts a commit
US=$'\037' # stands between two fields
FS=$'\034' # marks the place for the names in the timeline
GS=$'\035' # replaces a line break inside a commit, and stands between two people

# How AI agents sign their commits, as author or in the last lines of the message, like
# "Co-authored-by: Claude Opus 5.6 <noreply@anthropic.com>". Each entry is a part of the
# name or the address, in lower case. 'git config mgitlog.agent' can add more.
AGENTS="noreply@anthropic.com|claude[bot]|noreply@openai.com|codex|cursoragent@cursor.com|cursor[bot]|\
copilot|gemini-cli|gemini-code-assist|noreply@google.com|antigravity@google.com|jules[bot]|devin-ai|\
openhands@|opencode|aider.chat|qwen-coder@|amp@ampcode.com|junie@jetbrains.com|agent@warp.dev|\
kiro-agent|noreply@cline.bot|vibe@mistral.ai|factory-droid|droid@factory.ai|windsurf-bot"

while IFS= read -r agent; do
    AGENTS+="|$agent"
done < <(git config --get-all mgitlog.agent 2>/dev/null)

# Settings of the shell that would disturb: CDPATH makes 'cd' print names, and git
# sets the others in hooks and aliases, where they point to one single repository.
unset CDPATH GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_PREFIX

show_help() {
    cat <<'EOF'
Usage: mgitlog [options] [git log options]

Run 'git log' in all Git repositories inside a folder. Everything that is not
listed here goes to git log, for example --since, --author, --grep, --stat, -n
or a path after '--'.

What to print (use only one of them):
  (nothing)           The log of each repository, one after another
  --mtimeline         One list of all commits, newest first, one line per commit
  --mjson             The same list as JSON, for scripts (needs jq)
  --msummary          One line per repository: commits, last activity, authors
  --mstale DURATION   Repositories without a commit for this long, such as
                      30d, 2w, 6m or 1y

Which commits:
  --mine              Only your own, by all names and email addresses that you use
                      in these repositories
  --magents           Only those that AI agents made or helped with, such as
                      Claude, Codex, Cursor or Copilot

Which repositories:
  --mroot DIR         Folder to search. Can be used more than once. Default: the
                      folders in 'git config mgitlog.root', or the current folder
  --mscandepth N      How many folder levels to search (default: 3)
  --mexclude TEXT     Skip repositories with TEXT in their path below the folder.
                      Can be used more than once.

Other:
  --mheader STYLE     Titles between the logs: 'auto' (default), 'always' (also
                      for repositories without matching commits) or 'never'
  --help, --version

--mtimeline, --mjson, --msummary and --mstale look at all local branches and
worktrees of each repository, also if a worktree is in a hidden or another folder.
Name a branch or a range to see only that one, for example HEAD for the current
branch.

Git reads a date without a time as that day at the current time. For the whole
day, write --since="2026-12-18 00:00".

Examples:
  # What did I do this week, in all my projects?
  mgitlog --mroot ~/projects --mtimeline --mine --since="1 week ago"

  # What did AI agents do since yesterday?
  mgitlog --mroot ~/projects --mtimeline --magents --since=yesterday

  # What is not pushed yet?
  mgitlog --mroot ~/projects --mtimeline --not --remotes

  # Where did something happen this month?
  mgitlog --mroot ~/projects --msummary --since="1 month ago"
EOF
}

fail() {
    printf 'mgitlog: %s\n' "$1" >&2
    exit 1
}

number_of() { # 1 commit, 2 commits
    if (($1 == 1)); then echo "1 $2"; else echo "$1 $3"; fi
}

#===============================================================================
# Read the options
#===============================================================================

mode=log       # what to print: log, timeline, json, summary or stale
mine=false     # only the user's own commits
by_agents=false # only commits of AI agents
roots=()       # folders to search
levels=3       # how many folder levels to search
excludes=()    # skip repositories with one of these in their path
header=auto    # titles between the logs: auto, always or never
stale_after="" # the duration of --mstale
git_args=()    # everything else goes to git log

set_mode() {
    if [[ $mode != log && $mode != "$1" ]]; then
        fail "use only one of --mtimeline, --mjson, --msummary and --mstale"
    fi
    mode=$1
}

while (($#)); do
    case $1 in
        # --mroot=DIR means the same as --mroot DIR
        --mroot=* | --mscandepth=* | --mexclude=* | --mheader=* | --mstale=*)
            set -- "${1%%=*}" "${1#*=}" "${@:2}"
            ;;
    esac
    case $1 in
        --mroot | --mscandepth | --mexclude | --mstale)
            [[ -n ${2:-} ]] || fail "$1 needs a value, see mgitlog --help"
            ;;
    esac
    case $1 in
        --help | -h)
            show_help
            exit
            ;;
        --version)
            echo "$VERSION"
            exit
            ;;
        --mtimeline | --mjson | --msummary) set_mode "${1#--m}" ;;
        --mstale)
            set_mode stale
            stale_after=$2
            shift
            ;;
        --mine) mine=true ;;
        --magents) by_agents=true ;;
        --mroot)
            roots+=("$2")
            shift
            ;;
        --mscandepth)
            [[ $2 =~ ^[0-9]+$ ]] || fail "--mscandepth needs a number, not '$2'"
            levels=$((10#$2))
            shift
            ;;
        --mexclude)
            excludes+=("$2")
            shift
            ;;
        --mheader)
            [[ ${2:-} =~ ^(auto|always|never)$ ]] || fail "--mheader needs auto, always or never"
            header=$2
            shift
            ;;
        --mparallelize) fail "--mparallelize is gone, repositories are always read in parallel now" ;;
        --output | --output=*) fail "$1 would write into every repository, use > FILE instead" ;;
        --)
            git_args+=("$@")
            break
            ;;
        *) git_args+=("$1") ;;
    esac
    shift
done

command -v git >/dev/null || fail "git is not installed"
# On macOS, /usr/bin/git only looks for the real git and starts it. Calling that one
# directly is more than twice as fast.
git_folder=$(git --exec-path) || exit 1
PATH=$git_folder:$PATH

if [[ $mode == json ]]; then
    command -v jq >/dev/null || fail "--mjson needs jq, see https://jqlang.org"
fi

if $by_agents && [[ $mode == log || $mode == stale ]]; then
    fail "--magents only works with --mtimeline, --mjson or --msummary"
fi

if [[ $mode == stale ]]; then
    [[ $stale_after =~ ^([0-9]+)([dwmy]?)$ ]] ||
        fail "--mstale needs a duration such as 30d, 2w, 6m or 1y, not '$stale_after'"
    case ${BASH_REMATCH[2]} in
        w) days=7 ;;
        m) days=30 ;;
        y) days=365 ;;
        *) days=1 ;;
    esac
    stale_before=$(($(date +%s) - 10#${BASH_REMATCH[1]} * days * 86400))
fi

#-------------------------------------------------------------------------------
# The timeline and the other overviews print their own lines. So take out the
# git log options that would change these lines, and remember what they ask for.
#-------------------------------------------------------------------------------

# What the timeline shows for each commit. After the message, there are two colours for
# the names, which show_timeline puts between them.
text="%C(auto)%h%C(auto,reset)  %s$FS%C(auto,dim)$FS%C(auto,reset)$FS"
limit=-1             # -n, counts for the whole list and not for each repository
oldest_first=false   # --reverse
all_branches=false   # --branches
names_branches=false # --all, --remotes and similar options
words=()             # what could be a branch, a range or a path

read_git_args() {
    local previous="" kept=() not=0
    while (($#)); do
        case $1 in
            --) break ;;
            --oneline | --pretty=oneline | --format=oneline) ;; # the timeline does that anyway
            --pretty | --pretty=medium | --format=medium)
                text="%C(auto)commit %H%C(auto,reset)%nAuthor: %aN <%aE>%nDate:   %ad%n%n%w(0,4,4)%B"
                ;;
            --pretty=*%* | --format=*%*)
                text=${1#*=}
                text=${text#format:}
                text=${text#tformat:}
                ;;
            --pretty=* | --format=*)
                fail "$1 doesn't work with --m$mode, use --oneline, --pretty=medium or --format='%h %s'"
                ;;
            --graph | --show-signature | --skip | --skip=* | -L* | -g | --walk-reflogs | --log-size | --line-prefix*)
                fail "$1 only works without --m$mode"
                ;;
            --reverse) oldest_first=true ;;
            --max-count=*) limit=${1#*=} ;;
            -n?*) limit=${1#-n} ;;
            -[0-9]*) limit=${1#-} ;;
            -n | --max-count) limit="" ;; # the number comes next
            *)
                if [[ $previous == -n || $previous == --max-count ]]; then
                    limit=$1
                else
                    kept+=("$1")
                    find_revision "$1" "$previous"
                fi
                ;;
        esac
        previous=$1
        shift
    done
    [[ $limit =~ ^-?[0-9]+$ ]] || fail "-n needs a number, not '$limit'"
    # With a limit, git can stop early. But it doesn't know which commits are from agents.
    ((limit >= 0)) && ! $by_agents && kept+=("--max-count=$limit")
    git_args=(${kept[@]+"${kept[@]}"} "$@")
}

# Does this argument say which commits to look at?  $1 = argument   $2 = the one before
find_revision() {
    case $1 in
        --not) not=$((1 - not)) ;; # what follows is only left out
        --branches) ((not)) || all_branches=true ;;
        --all | --branches=* | --tags* | --remotes* | --glob*) ((not)) || names_branches=true ;;
        -* | ^*) ;;
        *)
            case $2 in
                --author | --committer | --grep | --since | --after | --until | --before | --date | -S | -G) ;;
                *) ((not)) || words+=("$1") ;;
            esac
            ;;
    esac
}

[[ $mode != log ]] && read_git_args ${git_args[@]+"${git_args[@]}"}

#===============================================================================
# Find the repositories
#===============================================================================

repo_paths=() # folder of each repository
repo_names=() # its path below the searched folder, shown in the output
seen=$'\n'    # all paths so far, to add none twice

# Search a folder, but skip hidden folders and node_modules. The search ends at each
# repository. Only the root folder can be one and have others inside, for example a
# main project with submodules.
#   $1 = folder   $2 = its path below the root folder   $3 = levels left
find_repos() {
    local dir=$1 name=$2 left=$3 text child child_name
    for text in ${excludes[@]+"${excludes[@]}"}; do
        [[ $name == *"$text"* ]] && return
    done
    if [[ -f $dir/.git || -f $dir/.git/HEAD ]]; then # .git is a file in worktrees and submodules
        if [[ $seen != *$'\n'"$dir"$'\n'* ]]; then
            seen+=$dir$'\n'
            repo_paths+=("$dir")
            repo_names+=("${name:+$prefix}${name:-${dir##*/}}")
        fi
        [[ -z $name ]] || return
    fi
    ((left > 0)) || return
    for child in "$dir"/*; do
        child_name=${child##*/}
        [[ -d $child && $child_name != node_modules ]] || continue
        if [[ -L $child ]]; then child=$(cd -P -- "$child" && pwd) || continue; fi
        find_repos "$child" "${name:+$name/}$child_name" $((left - 1))
    done
}

# All overviews look at all branches of a repository. A linked worktree has the
# same branches, so leave it out if its main repository is in the list too.
drop_worktrees() {
    local i dir git_dir git_dirs=() paths=() names=()
    for dir in "${repo_paths[@]}"; do
        [[ -d $dir/.git ]] && git_dirs+=("$dir/.git")
    done
    for i in "${!repo_paths[@]}"; do
        dir=${repo_paths[i]}
        if [[ -f $dir/.git ]]; then
            git_dir=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
            for dir in ${git_dirs[@]+"${git_dirs[@]}"}; do
                [[ $dir -ef $git_dir ]] && continue 2
            done
            git_dirs+=("$git_dir")
        fi
        paths+=("${repo_paths[i]}")
        names+=("${repo_names[i]}")
    done
    repo_paths=("${paths[@]}")
    repo_names=("${names[@]}")
}

if ((${#roots[@]} == 0)); then
    while IFS= read -r root; do
        roots+=("$root")
    done < <(git config --get-all --type=path mgitlog.root)
fi
((${#roots[@]})) || roots=("$PWD")

exit_code=0
root_dirs=()
for root in "${roots[@]}"; do
    [[ $root =~ ^~(/|$) ]] && root=${HOME-}${root:1} # the shell leaves the ~ in --mroot=~/projects
    if dir=$(cd -P -- "$root" 2>/dev/null && pwd); then
        root_dirs+=("$dir")
    else
        echo "mgitlog: can't open the folder $root" >&2
        exit_code=1 # but show the others, maybe this one is on a disk that isn't connected
    fi
done
((${#root_dirs[@]})) || exit 1

# With several folders, the names start at the folder that all of them are in. This
# tells work/api and private/api apart.
common=${root_dirs[0]%/*}
for dir in "${root_dirs[@]}"; do
    while [[ $dir != "$common"/* ]]; do common=${common%/*}; done
done
for dir in "${root_dirs[@]}"; do
    prefix=""
    ((${#root_dirs[@]} > 1)) && prefix=${dir#"$common"/}/
    find_repos "$dir" "" "$levels"
done

searched="below ${root_dirs[*]} ($(number_of "$levels" "folder level" "folder levels") searched)"
((${#repo_paths[@]})) || fail "no Git repositories $searched"
[[ $mode != log ]] && drop_worktrees
searched="$(number_of ${#repo_paths[@]} repository repositories) $searched"

parallel=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || parallel=4

#-------------------------------------------------------------------------------
# --mine: find all names and addresses of the user. Many people have more than one,
# for example for work and for private projects. So ask git in every repository who
# would be the author of a new commit, and look for all of them everywhere.
#-------------------------------------------------------------------------------

my_authors=()       # options for git log that match any of them
several_users=false # does the user have more than one address?

find_my_authors() {
    local who fixed=false special='[].*+?(){}|^$\\[]' addresses=0
    case " $(git config grep.patternType) ${git_args[*]-} " in
        " fixed "* | *" -F "* | *" --fixed-strings "*) fixed=true ;;
    esac
    # shellcheck disable=SC2016 # $1 and $me belong to the sh below
    while IFS= read -r who; do # <jane@example.com> or Jane Doe <
        [[ $who == "<"* ]] && ((++addresses > 1)) && several_users=true
        if ! $fixed; then
            who=${who//$special/.}
            [[ $who == "<"* ]] || who="^$who"
        fi
        my_authors+=("--author=$who")
    done < <(printf '%s\0' / "${repo_paths[@]}" |
        xargs -0 -n 1 -P "$parallel" sh -c '
            me=$(git -C "$1" var GIT_AUTHOR_IDENT) && printf "%s\n" "$me" &&
                git -C "$1" check-mailmap "${me% * *}" # a .mailmap can give the user another name
        ' sh 2>/dev/null |
        LC_ALL=C awk '{
            sub(/ [0-9]+ [-+][0-9]+$/, "") # the time
            address = $0; sub(/^.* </, "<", address)
            name = $0; sub(/<[^<]*$/, "<", name)
            if (!seen[name]++) print name
            if (!seen[address]++) print address
        }')
    ((${#my_authors[@]})) ||
        fail "--mine needs your name, set it with: git config --global user.name \"Your Name\""
}

$mine && find_my_authors

name_width=0
for name in "${repo_names[@]}"; do
    ((${#name} > name_width)) && name_width=${#name}
done

#===============================================================================
# Read one repository
#===============================================================================

# Does the user name a branch or a range that this repository has?  $1 = folder
names_revision() {
    local word
    $names_branches && return
    for word in ${words[@]+"${words[@]}"}; do
        [[ -n $(git -C "$1" rev-parse --revs-only --no-flags "$word" 2>/dev/null) ]] && return
    done
    return 1
}

# Run git log. $1 = folder, the rest are our own options
git_log() {
    local dir=$1 args=("${@:2}" ${my_authors[@]+"${my_authors[@]}"}) key value
    # The overviews look at all branches, unless the user names a branch or a range
    if [[ $mode != log ]] && { $all_branches || ! names_revision "$dir"; }; then
        args+=(--branches)
        [[ $mode == stale ]] && args+=(--remotes)
        # A worktree doesn't need a branch, so add what is checked out in each one
        while read -r key value; do
            [[ $key == HEAD && $value == *[!0]* ]] && args+=("$value")
        done < <(git -C "$dir" worktree list --porcelain)
    fi
    git -C "$dir" log ${args[@]+"${args[@]}"} ${git_args[@]+"${git_args[@]}"} && return
    # A new repository without commits is not an error
    git -C "$dir" symbolic-ref -q HEAD >/dev/null && ! git -C "$dir" rev-parse -q --verify HEAD >/dev/null
}

# Print what the current mode needs from repository number $1
read_repo() {
    local dir=${repo_paths[$1]} name=${repo_names[$1]} gap commit
    local people="%aN <%aE>%x1d%(trailers:key=Co-authored-by,valueonly,unfold,separator=%x1d)"
    local start="%x1e%ct%x1f%H%x1f$people%x1f" safe_name=${repo_names[$1]//\%/%%}
    case $mode in
        log) git_log "$dir" ;;
        timeline)
            printf -v gap '%*s' $((name_width - ${#name})) ""
            git_log "$dir" --no-show-signature --date=format-local:"%Y-%m-%d %H:%M" \
                --pretty=format:"$start%cd  %C(auto,cyan)$safe_name%C(auto,reset)$gap  $text"
            ;;
        json)
            git_log "$dir" --no-show-signature --encoding=UTF-8 \
                --pretty=format:"$start$safe_name$US${dir//\%/%%}$US%aN%x1f%aE%x1f%aI%x1f%cI%x1f%s%x1f%b%x1f"
            ;;
        summary)
            git_log "$dir" --no-show-signature --pretty=format:"%x1e%ct%x1f%cr%x1f$people" |
                name=$name run_awk -F "$US" -v OFS="$US" "$awk_people"'
                    function add(name) {
                        if (!seen[name]++ && ++names <= 3) list = list (names > 1 ? ", " : "") name
                    }
                    /^\036/ && (by_agents == "false" || is_agent($3)) {
                        commits++
                        time = substr($1, 2) + 0
                        if (time > newest) { newest = time; last = $2 }
                        count = split($3, person, "\035")
                        if (by_agents == "false") add(author($3))
                        else for (i = 1; i <= count; i++) if (is_agent(person[i])) add(name_of(person[i]))
                    }
                    END {
                        if (names > 3) list = list " +" names - 3
                        print newest + 0, ENVIRON["name"], commits + 0, commits ? last : "-", commits ? list : "-"
                    }'
            ;;
        stale)
            commit=$(git_log "$dir" -1 --no-show-signature --pretty=format:"%ct$US$safe_name$US%cr$US%cs") || return
            if [[ -z $commit ]]; then
                commit="no commits"
                git -C "$dir" rev-parse -q --verify HEAD >/dev/null && commit="no matching commits"
                commit=0$US$name$US$commit$US-
            fi
            printf '%s\n' "${commit%%$'\n'*}" # only the first line, without --stat and the like
            ;;
    esac
}

#===============================================================================
# Print the result
#===============================================================================

# For awk: the people of a commit stand in one field, first the author and then all
# co-authors, each as "name <address>"
awk_people='
    BEGIN { split(tolower(agents), agent, "|") }
    function is_agent(people,   i) {
        for (i in agent) if (index(tolower(people), agent[i])) return 1
        return 0
    }
    # "Claude Opus 5.6 (1M context) <noreply@anthropic.com>" becomes "Claude Opus 5.6"
    function name_of(person) {
        sub(/ *<.*/, "", person)
        sub(/ *\([^(]*\)$/, "", person)
        return person
    }
    # The author. With --mine, the name is always the same, so show which address it was,
    # and for the addresses of GitHub only the user name.
    function author(person) {
        sub(/\035.*/, "", person) # without the co-authors
        if (mine == "false") return name_of(person)
        gsub(/^.*<|>.*$/, "", person)
        if (sub(/@users\.noreply\.github\.com$/, "", person)) sub(/^[0-9]+\+/, "", person)
        # Without a setting, git makes up an address from the name of the computer
        return length(person) > 40 ? substr(person, 1, 37) "..." : person
    }'

run_awk() {
    LC_ALL=C awk -v agents="$AGENTS" -v by_agents="$by_agents" -v mine="$mine" -v several_users="$several_users" "$@"
}

print_log() {
    [[ -s $tmp/$1 ]] && commits=1
    [[ -s $tmp/$1 || $header == always ]] || return
    {
        [[ $header == never ]] ||
            printf '%s [%s]\n----------------------------------------\n\n' "${repo_names[$1]}" "${repo_paths[$1]}"
        cat "$tmp/$1"
        echo
    } 2>/dev/null || exit 141 # nobody reads any more, for example after '| head'
}

# One line per commit: time, hash, text. Newest first, and each commit only once,
# even if it is in several clones of a repository.
sorted_commits() {
    cat "${results[@]}" | run_awk -v RS="$RS" -v gs="$GS" "$awk_people"'
        function finish() {
            sub(/\n+$/, "", commit)
            gsub(/\n/, gs, commit)
            if (commit != "") print commit
            commit = ""
        }
        /^[0-9]+\037[0-9a-f]+\037/ {
            finish()
            split($0, field, "\037")
            skip = seen[field[2]]++ || (by_agents == "true" && !is_agent(field[3]))
        }
        !skip { commit = commit $0 } # without a time and a hash, it is still the same commit
        END { finish() }' |
        LC_ALL=C sort -s -t "$US" -k1,1nr |
        LC_ALL=C awk -v limit="$limit" -v oldest_first="$oldest_first" '
            limit >= 0 && NR > limit { next }
            oldest_first == "true" { line[++lines] = $0; next }
            { print }
            END { while (lines) print line[lines--] }'
}

show_timeline() {
    run_awk -F "$US" "$awk_people"'
        # "Jane + Claude Opus 5.6"
        function names(people,   person, count, i, name, seen, list, more) {
            list = mine == "true" && several_users == "false" ? "" : author(people)
            if (people ~ /\035$/) return list # no co-authors
            count = split(people, person, "\035")
            for (i = 1; i <= count; i++) {
                name = tolower(name_of(person[i]))
                sub(/\[bot\]$/, "", name)
                if (seen[name]++ || i == 1) continue # often, the author is a co-author too
                if (++more <= 3) list = list (list == "" ? "" : " ") "+ " name_of(person[i])
            }
            return list (more > 3 ? " + " more - 3 " more" : "")
        }
        {
            line = substr($0, length($1) + length($2) + length($3) + 4)
            if (split(line, part, "\034") >= 4) {
                who = names($3)
                sub(/^---\035/, "\035", part[4]) # git adds this line for --stat -p
                line = part[1] (who == "" ? "" : "  " part[2] "(" who ")" part[3]) part[4]
            }
            breaks = gsub(/\035/, "\n", line)
            print line
            if (breaks) print ""
        }'
}

show_json() {
    jq -Rn '[inputs | split("\u001f") | {
        repo: .[3],
        path: .[4],
        hash: .[1],
        author: { name: .[5], email: .[6] },
        co_authors: [.[2] | split("\u001d")[1:][] | select(. != "") | {
            name: sub(" *<.*"; ""),
            email: ((capture("<(?<email>[^>]*)>") | .email) // null)
        }],
        author_date: .[7],
        commit_date: .[8],
        timestamp: (.[0] | tonumber),
        subject: .[9],
        body: (.[10] | split("\u001d") | join("\n") | rtrimstr("\n"))
    }]'
}

show_summary() {
    {
        echo "REPO${US}COMMITS${US}LAST ACTIVITY${US}$($by_agents && echo AGENTS || echo AUTHORS)"
        LC_ALL=C sort -s -t "$US" -k1,1nr "${results[@]}" | LC_ALL=C cut -d "$US" -f 2-
    } | show_table
}

show_stale() {
    LC_ALL=C sort -s -t "$US" -k1,1n "${results[@]}" |
        LC_ALL=C awk -F "$US" -v before="$stale_before" '
            $1 + 0 < before {
                if (!rows++) print "REPO\037LAST COMMIT\037DATE"
                sub(/^[0-9]+\037/, "")
                print
            }
            END { if (!rows) print "No stale repositories." }' | show_table
}

# Align the columns
show_table() {
    LC_ALL=C awk -F "$US" '
        function length_of(s) { gsub(/[\200-\277]/, "", s); return length(s) } # in characters, not bytes
        {
            for (c = 1; c <= NF; c++) {
                cell[NR, c] = $c
                if (length_of($c) > width[c]) width[c] = length_of($c)
            }
            columns = NF
        }
        END {
            for (r = 1; r <= NR; r++) {
                line = ""
                for (c = 1; c <= columns; c++) {
                    gap = ""
                    while (length(gap) < width[c] - length_of(cell[r, c])) gap = gap " "
                    line = line (cell[1, c] == "COMMITS" ? gap cell[r, c] : cell[r, c] gap) "  "
                }
                sub(/ +$/, "", line)
                print line
            }
        }'
}

# Say once what went wrong, with all repositories that have the same problem
report_failures() {
    local i line message
    for i in "${failed[@]}"; do
        message=""
        while IFS= read -r line; do
            [[ $line == "fatal: "* ]] && message=${line#fatal: } && break
            message=${message:-$line}
        done <"$tmp/$i.err"
        printf '%s\n' "$message$US${repo_names[i]}"
    done | LC_ALL=C awk -F "$US" -v all="$((${#failed[@]} == ${#repo_paths[@]}))" '
        !count[$1]++ { problem[++problems] = $1; names[$1] = $2; next }
        count[$1] <= 5 { names[$1] = names[$1] ", " $2 }
        END {
            for (i = 1; i <= problems; i++) {
                p = problem[i]
                more = count[p] > 5 ? " and " count[p] - 5 " more" : ""
                print "mgitlog: " (all && problems == 1 ? "" : "skipped " names[p] more ": ") p
            }
        }' >&"$problems_to"
}

#===============================================================================
# Main
#===============================================================================

pids=()       # running git logs
results=()    # files with what they printed
failed=()     # numbers of the repositories with a problem
commits=0     # how many are in the timeline
problems_to=2 # where to report them

finish_repo() {
    if wait "${pids[$1]}"; then results+=("$tmp/$1"); else failed+=("$1"); fi
    [[ $mode == log ]] && print_log "$1"
}

main() {
    local i total=${#repo_paths[@]} status=$exit_code

    # Before a new git log starts, wait for the one that started $parallel earlier
    for ((i = 0; i < total + parallel; i++)); do
        ((i >= parallel)) && finish_repo $((i - parallel))
        if ((i < total)); then
            read_repo "$i" >"$tmp/$i" 2>"$tmp/$i.err" &
            pids[i]=$!
        fi
    done

    if ((${#results[@]})); then
        case $mode in
            timeline)
                sorted_commits >"$tmp/list"
                commits=$(($(wc -l <"$tmp/list")))
                show_timeline <"$tmp/list"
                ;;
            json) sorted_commits | show_json ;;
            summary) show_summary ;;
            stale) show_stale ;;
        esac || status=$?
    fi
    if ((${#failed[@]})); then
        report_failures
        status=1
    fi
    # Say what was searched. AI agents search again and again if they are not sure that
    # they have seen everything. In a terminal, it only helps if nothing was found.
    if ((${#failed[@]} < total)); then
        if [[ $mode == log || $mode == timeline ]] && ((commits == 0)); then
            echo "mgitlog: no matching commits in $searched" >&"$problems_to"
        elif [[ $mode == timeline && ! -t 2 ]]; then
            echo "mgitlog: $(number_of "$commits" commit commits) in $searched" >&2
        fi
    fi
    exit "$status"
}

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

pager=""
if [[ -t 1 ]]; then
    # In a terminal, look like git log: colours, branch names and a pager
    export GIT_PAGER_IN_USE=true LESS="${LESS-FRX}" LV="${LV--c}"
    # The output goes through a file, so git can't ask the terminal how wide it is
    export COLUMNS="${COLUMNS:-$(stty size 2>/dev/null </dev/tty | cut -d " " -f 2)}"
    pager=$(git config pager.log)
    case $pager in
        "" | true | yes | on | 1) pager=$(git var GIT_PAGER) ;;
        false | no | off | 0) pager="" ;;
        *) pager=${GIT_PAGER-$pager} ;;
    esac
fi

# Everything runs in a process group of its own. This way, all git logs can be stopped
# together when the user presses Ctrl-C, closes the window or leaves the pager early.
# (Bash 3.2 sometimes prints a message about the group, so stderr is off for a moment.)
stop() { kill -TERM "-$group" 2>/dev/null; }

status=0
if [[ -z $pager || $pager == cat ]]; then
    set -m
    { (main) </dev/null 2>&3 & } 3>&2 2>/dev/null
    group=$!
    set +m
    trap 'stop; exit 130' INT TERM HUP
    wait "$group" 2>/dev/null || status=$?
    stop
else
    [[ -t 2 ]] && problems_to=1 # show problems in the pager too
    mkfifo "$tmp/output"
    set -m
    { (main) </dev/null >"$tmp/output" 2>&3 & } 3>&2 2>/dev/null
    group=$!
    set +m
    trap 'stop; exit 130' INT TERM HUP
    # On macOS, less doesn't notice the end of a named pipe and waits forever. With cat
    # in between, it reads from a normal one.
    sh -c "$pager" < <(cat "$tmp/output")
    stop
    wait "$group" 2>/dev/null || status=$?
    ((status > 128)) && status=0 # stopped, because the user left the pager
fi
exit "$status"
