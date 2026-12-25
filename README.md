# mgitlog

[![CI](https://github.com/thomasklein/mgitlog/actions/workflows/ci.yml/badge.svg)](https://github.com/thomasklein/mgitlog/actions/workflows/ci.yml)

**See what happened in all your Git repositories, in one list.**

![mgitlog --mtimeline prints one line per commit from all repositories: date, repository, commit, message and author](docs/timeline.svg)

- **All projects at once.** Finds every repository in a folder and sorts the commits by time.
- **All branches and worktrees.** You also see what your coding agents did there. No commit is listed twice.
- **Still `git log`.** `--since`, `--author`, `--grep`, `--stat`, a path: its options work here too.
- **Small and fast.** One Bash script that reads all repositories in parallel. 50,000 commits take about a second.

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
| What did I do this week? | `mgitlog --mtimeline --mine --since="1 week ago"` |
| Which files did I change today? | `mgitlog --mtimeline --mine --stat --since=midnight` |
| What did Claude do since yesterday? | `mgitlog --mtimeline -i --grep="co-authored-by: claude" --since=yesterday` |
| What is not pushed yet? | `mgitlog --mtimeline --not --remotes` |
| What happened with ticket ABC-123? | `mgitlog --mtimeline --grep=ABC-123` |
| When did this function change? | `mgitlog --mtimeline -S parsePrice` |
| Where was my team active? | `mgitlog --msummary --branches --remotes --since="1 month ago"` |
| Which projects are asleep? | `mgitlog --mstale 6m` |

## Outputs

**`--mtimeline`** is the list in the picture above. Add `--stat` or `-p` to see the changes, `--pretty=medium` for the
whole messages, or your own `--format`. `-n 20` shows the 20 newest commits of all repositories together, `--reverse`
starts with the oldest.

**`--msummary`** shows one line per repository, the most recent first:

```text
REPO            COMMITS  LAST ACTIVITY  AUTHORS
website               2  15 hours ago   Jane Smith
api                   4  2 days ago     Jane Smith, Tom Weber
clients/museum        0  -              -
```

**`--mstale 6m`** shows the repositories without a commit for six months. `30d`, `2w` and `1y` work too:

```text
REPO            LAST COMMIT   DATE
clients/museum  9 months ago  2026-04-02
```

**`--mjson`** prints the timeline as JSON. It needs [jq](https://jqlang.org).

```json
[
  {
    "repo": "clients/bakery",
    "path": "/home/jane/projects/clients/bakery",
    "hash": "9b22da9f7c1e4b0d8a6f5e3c2b1a09876543210f",
    "author": { "name": "Jane Smith", "email": "jane@example.com" },
    "author_date": "2026-12-17T14:30:00+01:00",
    "commit_date": "2026-12-17T14:30:00+01:00",
    "timestamp": 1797514200,
    "subject": "fix: total price with discount",
    "body": "The discount was applied twice."
  }
]
```

For example, to count your commits per day:

```bash
mgitlog --mjson --mine --since="1 month ago" | jq -r '.[].commit_date[:10]' | sort | uniq -c
```

**Without any of these**, you get the normal `git log` of each repository, one after another, with a title above each.

## For AI agents

Put this into your `CLAUDE.md` or `AGENTS.md`. Then you can ask your agent: "What did I do last week?"

```markdown
To see what happened in my projects, run `mgitlog --mjson --mine --since="1 week ago"`. It prints my commits
from all repositories as JSON. The options of `git log` work too, `mgitlog --help` explains the others.
```

## Options

| Option | |
| --- | --- |
| `--mine` | Only your own commits, by the email address that is set in each repository |
| `--mroot DIR` | Folder to search. Can be used more than once. Default: `mgitlog.root` from your Git config, or the current folder |
| `--mscandepth N` | How many folder levels to search. Default: 3 |
| `--mexclude TEXT` | Skip repositories with this text in their path below the folder. Can be used more than once |
| `--mheader STYLE` | Titles between the logs: `auto`, `always` (also without matching commits) or `never` |

Everything else goes to `git log`. The order of the options doesn't matter.

## Good to know

- **Branches:** the four overviews look at all local branches and worktrees. To see less, name a branch or a range:
  `mgitlog --mtimeline HEAD` shows only the current branches. To see more, add `--branches --remotes`.
- **Your computer only:** mgitlog never downloads anything. Run `git fetch` first if you want to see new work of others.
- **Dates:** Git reads `--since=2026-12-18` as that day *at the current time*. For the whole day, write
  `--since="2026-12-18 00:00"`.
- **Search:** hidden folders and `node_modules` are skipped, and the search ends at each repository. If one of your
  repositories contains others, for example as submodules, name it too: `--mroot ~/projects --mroot ~/projects/company`.
- **In a terminal**, you get colours and a pager with the settings of your Git config. In a pipe, you get plain text.
- **Problems** go to stderr with the name of the repository. The exit code is 1 then, and the others are still shown.

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)
