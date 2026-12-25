# mgitlog

[![CI](https://github.com/thomasklein/mgitlog/actions/workflows/ci.yml/badge.svg)](https://github.com/thomasklein/mgitlog/actions/workflows/ci.yml)

**See what happened in all your Git repositories, in one list.**

![mgitlog prints one line per commit from all repositories: date, repository, commit, message, author and AI agent](docs/list.svg)

- **All projects at once.** Finds every repository in a folder and sorts the commits by time.
- **All branches and worktrees.** Also the work that nobody has merged or pushed yet. No commit is listed twice.
- **You and your agents.** Finds your commits under all your email addresses, and shows what Claude, Codex, Cursor and
  other AI agents did.
- **Still `git log`.** `--since`, `--author`, `--grep`, `--stat`, a path: its options work here too.
- **Small and fast.** One Bash script that reads all repositories in parallel. 50,000 commits take about two seconds.

## Install

```bash
git clone https://github.com/thomasklein/mgitlog ~/.mgitlog
sudo mkdir -p /usr/local/bin
sudo ln -s ~/.mgitlog/mgitlog.sh /usr/local/bin/mgitlog
```

Then tell it where your projects are:

```bash
git config --global mgitlog.root ~/projects
```

You need Git 2.31 or newer, on macOS, Linux or WSL. To update, run `git -C ~/.mgitlog pull`.

## What do you want to know?

| Question | Command |
| --- | --- |
| What did I do this week? | `mgitlog --mine --since="1 week ago"` |
| Which files did I change today? | `mgitlog --mine --stat --since=midnight` |
| What did AI agents do since yesterday? | `mgitlog --agents --since=yesterday` |
| Which agents work in which project? | `mgitlog --summary --agents --since="1 month ago"` |
| What is not pushed yet? | `mgitlog --not --remotes` |
| What is not in `main` yet? | `mgitlog --not main` |
| What happened with ticket ABC-123? | `mgitlog --grep=ABC-123` |
| What did commit 9b22da9 change? | `mgitlog -n 1 -p 9b22da9` |
| When did this function change? | `mgitlog -S parsePrice` |
| Where was my team active? | `mgitlog --summary --branches --remotes --since="1 month ago"` |
| Which projects are asleep? | `mgitlog --stale 6m` |

## You and your agents

**`--mine`** finds your commits under all your names and email addresses, for example from work and from private
projects. mgitlog asks Git in every repository who you are there, and then looks for all of them everywhere. (Somebody
with exactly the same name would be in the list, too.) If you use more than one address, the list shows which one it was.
From GitHub's no-reply addresses, it only shows the user name:

```text
2026-12-17 14:30  clients/bakery  9b22da9  fix: total price with discount  (jane@example.com)
2026-12-17 11:21  api             9f3a5f7  test: search by postcode  (jane-work + Claude Opus 5.6)
```

**`--agents`** shows what AI agents made or helped with, such as Claude, Codex, Cursor, Copilot or Gemini. Add `-p` to
see every change. mgitlog knows them by their signature, for example `Co-authored-by: Codex <noreply@openai.com>`. Most
agents sign on their own, but a commit without a signature can't be found. If an agent is missing, add a part of its
name or address:

```bash
git config --global --add mgitlog.agent "my-agent@example.com"
```

Both options work together: `--mine --agents` shows what your agents did for you.

## Outputs

**The list** in the picture above is the normal output. Add `--stat` or `-p` to see the changes, `--pretty=medium` for the
whole messages, or your own `--format`. `-n 20` shows the 20 newest commits of all repositories together, `--reverse`
starts with the oldest.

**`--summary`** shows one line per repository, the most recent first:

```text
REPO            COMMITS  LAST ACTIVITY  AUTHORS
website               2  15 hours ago   Jane Smith
api                   4  2 days ago     Jane Smith, Tom Weber
clients/museum        0  -              -
```

**`--stale 6m`** shows the repositories without a commit for six months. `30d`, `2w` and `1y` work too:

```text
REPO            LAST COMMIT   DATE
clients/museum  9 months ago  2026-04-02
```

**`--json`** prints the list as JSON. It needs [jq](https://jqlang.org).

```json
[
  {
    "repo": "api",
    "path": "/home/jane/projects/api",
    "hash": "9f3a5f750de5ca6763429e038865ce55eb5eb549",
    "author": { "name": "Jane Smith", "email": "4711+jane-work@users.noreply.github.com" },
    "co_authors": [{ "name": "Claude Opus 5.6", "email": "noreply@anthropic.com" }],
    "author_date": "2026-12-17T11:21:00+01:00",
    "commit_date": "2026-12-17T11:21:00+01:00",
    "timestamp": 1797502860,
    "subject": "test: search by postcode",
    "body": "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
  }
]
```

For example, to count your commits per day:

```bash
mgitlog --json --mine --since="1 month ago" | jq -r '.[].commit_date[:10]' | sort | uniq -c
```

**`--each`** prints the normal `git log` of each repository, one after another, with a title above each.

## For AI agents

Your agent can use mgitlog too. This skill teaches it how, in Claude Code, Codex, Cursor and many others:

```bash
npx skills add thomasklein/mgitlog
```

Then just ask: "What did I do this week?", "What did the agents do last night?" or "Write my standup notes."

The skill is only [one short file](skills/mgitlog/SKILL.md). It prefers the list to JSON, because the same commits are
4 to 11 times longer as JSON.

## Options

| Option | |
| --- | --- |
| `--mine` | Only your own commits, by all names and email addresses that you use in these repositories |
| `--agents` | Only commits that AI agents made or helped with |
| `--in DIR` | Folder to search. Can be used more than once. Default: `mgitlog.root` from your Git config, or the current folder |
| `--depth N` | How many folder levels to search. Default: 3 |
| `--ignore TEXT` | Skip repositories with this text in their path below the folder. Can be used more than once |
| `--titles STYLE` | Titles between the logs of `--each`: `auto`, `always` (also without matching commits) or `never` |

Everything else goes to `git log`. The order of the options doesn't matter.

## Good to know

- **Branches:** mgitlog looks at all local branches and worktrees, also if a worktree is in another folder. To see less,
  name a branch or a range: `mgitlog HEAD` shows only the current branches. To see more, add `--branches --remotes`. A
  repository that doesn't have the branch is reported as a problem. Only `--each` starts at the current branch, like
  `git log`.
- **Old names:** did you use another name in the past? Add it to a [mailmap](https://git-scm.com/docs/gitmailmap), and
  `--mine` finds these commits too.
- **Your computer only:** mgitlog shows what is on your computer. Run `git fetch` first if you want to see new work of
  others.
- **Dates:** Git reads `--since=2026-12-18` as that day *at the current time*. For the whole day, write
  `--since="2026-12-18 00:00"`.
- **Search:** hidden folders and `node_modules` are skipped, and the search ends at each repository. If one of your
  repositories contains others, for example as submodules, name it too: `--in ~/projects --in ~/projects/company`.
- **In a terminal**, you get colours and a pager with the settings of your Git config. In a pipe, you get plain text.
- **Problems** go to stderr with the name of the repository. The exit code is 1 then, and the others are still shown.

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)
