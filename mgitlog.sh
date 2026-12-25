#!/usr/bin/env bash
#
# mgitlog - run 'git log' in all your repositories at once
# https://github.com/thomasklein/mgitlog
#
# Author: Thomas Klein
# License: MIT

set -uo pipefail

VERSION="2.0.0"

# Invisible characters that keep the parts of a commit apart
RS=$'\036' # starts a commit
US=$'\037' # stands between two fields
GS=$'\035' # replaces a line break inside a commit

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
  --mjson             The same list as JSON, for scripts and AI agents (needs jq)
  --msummary          One line per repository: commits, last activity, authors
  --mstale DURATION   Repositories without a commit for this long, such as
                      30d, 2w, 6m or 1y

Which commits:
  --mine              Only your own, by the email address set in each repository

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
worktrees. Name a branch or a range to see only that one, for example HEAD for
the current branch.

Git reads a date without a time as that day at the current time. For the whole
day, write --since="2026-12-18 00:00".

Examples:
  # What did I do this week, in all my projects?
  mgitlog --mroot ~/projects --mtimeline --mine --since="1 week ago"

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

#===============================================================================
# Read the options
#===============================================================================

mode=log       # what to print: log, timeline, json, summary or stale
mine=false     # only the user's own commits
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
        --mroot)
            roots+=("$2")
            shift
            ;;
        --mscandepth)
            [[ $2 =~ ^[0-9]+$ ]] || fail "--mscandepth needs a number, not '$2'"
            levels=$2
            shift
            ;;
        --mexclude)
            excludes+=("$2")
            shift
            ;;
        --mheader)
            header=auto
            if [[ ${2:-} =~ ^(auto|always|never)$ ]]; then
                header=$2
                shift
            fi
            ;;
        --mparallelize) fail "--mparallelize is gone, repositories are always read in parallel now" ;;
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

text="%C(auto)%h%C(auto,reset)  %s" # what the timeline shows for each commit
$mine || text+="  %C(auto,dim)(%aN)%C(auto,reset)"
limit=-1             # -n, counts for the whole list and not for each repository
oldest_first=false   # --reverse
names_branches=false # --all, --branches and similar options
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
            --graph | --show-signature | --skip | --skip=*) fail "$1 only works without --m$mode" ;;
            --reverse) oldest_first=true ;;
            *) kept+=("$1") ;;
        esac
        case $1 in
            --max-count=*) limit=${1#*=} ;;
            -n?*) limit=${1#-n} ;;
            -[0-9]*) limit=${1#-} ;;
            --not) not=$((1 - not)) ;; # what follows is only left out
            --all | --branches* | --tags* | --remotes* | --glob=*) ((not)) || names_branches=true ;;
            -*) ;;
            *)
                case $previous in
                    -n | --max-count) limit=$1 ;;
                    --author | --committer | --grep | --since | --after | --until | --before | --date | -S | -G) ;;
                    *) ((not)) || [[ $1 == ^* ]] || words+=("$1") ;;
                esac
                ;;
        esac
        previous=$1
        shift
    done
    git_args=(${kept[@]+"${kept[@]}"} "$@")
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

for root in "${roots[@]}"; do
    [[ $root =~ ^~(/|$) ]] && root=$HOME${root:1} # the shell leaves the ~ in --mroot=~/projects
    dir=$(cd -P -- "$root" 2>/dev/null && pwd) || fail "can't open the folder $root"
    prefix=""
    ((${#roots[@]} > 1)) && prefix=${dir##*/}/ # tells work/api and private/api apart
    find_repos "$dir" "" "$levels"
done

((${#repo_paths[@]})) || fail "no Git repositories found in ${roots[*]} ($levels folder levels searched)"
[[ $mode != log ]] && drop_worktrees

name_width=0
for name in "${repo_names[@]}"; do
    ((${#name} > name_width)) && name_width=${#name}
done

#===============================================================================
# Read one repository
#===============================================================================

# Run git log. $1 = folder, the rest are our own options
git_log() {
    local dir=$1 args=("${@:2}") email key value
    if $mine; then
        while IFS= read -r email; do
            if [[ " ${git_args[*]-} " != *" -F "* && " ${git_args[*]-} " != *" --fixed-strings "* ]]; then
                email=${email//./[.]}
                email=${email//+/[+]}
            fi
            args+=("--author=<$email>")
        done < <(git -C "$dir" config --get-all user.email)
        if [[ " ${args[*]-} " != *" --author="* ]]; then
            echo "--mine needs your email address, set it with: git config --global user.email you@example.com" >&2
            return 1
        fi
    fi
    # The overviews look at all branches, unless the user names a branch or a range
    if [[ $mode != log ]] && ! $names_branches && [[ ${#words[@]} == 0 ||
        -z $(git -C "$dir" rev-parse --revs-only --no-flags "${words[@]}" 2>/dev/null) ]]; then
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
    local start="%x1e%ct%x1f%H%x1f" safe_name=${repo_names[$1]//\%/%%}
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
            git_log "$dir" --no-show-signature --pretty=format:"%x1e%ct%x1f%cr%x1f%aN" |
                name=$name LC_ALL=C awk -F "$US" -v OFS="$US" '
                    /^\036/ {
                        commits++
                        time = substr($1, 2) + 0
                        if (time > newest) { newest = time; last = $2 }
                        if (!seen[$3]++ && ++people <= 3) authors = authors (people > 1 ? ", " : "") $3
                    }
                    END {
                        if (people > 3) authors = authors " +" people - 3
                        print newest + 0, ENVIRON["name"], commits + 0, commits ? last : "-", commits ? authors : "-"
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

print_log() {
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
    cat "${results[@]}" | LC_ALL=C awk -v RS="$RS" -v gs="$GS" '
        function finish() {
            sub(/\n+$/, "", commit)
            gsub(/\n/, gs, commit)
            if (commit != "") print commit
            commit = ""
        }
        /^[0-9]+\037[0-9a-f]+\037/ {
            finish()
            split($0, field, "\037")
            skip = seen[field[2]]++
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
    LC_ALL=C awk '{
        sub(/^[^\037]*\037[^\037]*\037/, "")
        breaks = gsub(/\035/, "\n")
        print
        if (breaks) print ""
    }'
}

show_json() {
    jq -Rn '[inputs | split("\u001f") | {
        repo: .[2],
        path: .[3],
        hash: .[1],
        author: { name: .[4], email: .[5] },
        author_date: .[6],
        commit_date: .[7],
        timestamp: (.[0] | tonumber),
        subject: .[8],
        body: (.[9] | split("\u001d") | join("\n") | rtrimstr("\n"))
    }]'
}

show_summary() {
    {
        echo "REPO${US}COMMITS${US}LAST ACTIVITY${US}AUTHORS"
        LC_ALL=C sort -s -t "$US" -k1,1nr "${results[@]}" | cut -d "$US" -f 2-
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
problems_to=2 # where to report them

finish_repo() {
    if wait "${pids[$1]}"; then results+=("$tmp/$1"); else failed+=("$1"); fi
    [[ $mode == log ]] && print_log "$1"
}

main() {
    local i total=${#repo_paths[@]} parallel status=0
    parallel=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || parallel=4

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
            timeline) sorted_commits | show_timeline ;;
            json) sorted_commits | show_json ;;
            summary) show_summary ;;
            stale) show_stale ;;
        esac || status=$?
    fi
    if ((${#failed[@]})); then
        report_failures
        status=1
    fi
    exit "$status"
}

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT

pager=""
if [[ -t 1 ]]; then
    # In a terminal, look like git log: colours, branch names and a pager
    export GIT_PAGER_IN_USE=true LESS="${LESS-FRX}" LV="${LV--c}"
    pager=$(git config pager.log)
    case $pager in
        "" | true | yes | on | 1) pager=$(git var GIT_PAGER) ;;
        false | no | off | 0) pager="" ;;
        *) pager=${GIT_PAGER-$pager} ;;
    esac
fi

# Everything runs in a process group of its own. This way, all git logs can be
# stopped together when the user presses Ctrl-C or leaves the pager early.
stop() { kill -TERM "-$group" 2>/dev/null; }

status=0
if [[ -z $pager || $pager == cat ]]; then
    set -m
    (main) </dev/null &
    group=$!
    set +m
    trap 'stop; exit 130' INT TERM
    wait "$group" 2>/dev/null || status=$?
    stop
else
    [[ -t 2 ]] && problems_to=1 # show problems in the pager too
    mkfifo "$tmp/output"
    set -m
    (main) </dev/null >"$tmp/output" &
    group=$!
    set +m
    trap 'stop; exit 130' INT TERM
    sh -c "$pager" <"$tmp/output"
    stop
    wait "$group" 2>/dev/null || status=$?
    ((status > 128)) && status=0 # stopped, because the user left the pager
fi
exit "$status"
