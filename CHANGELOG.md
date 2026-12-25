# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 2.0.0 - 2026-12-25

mgitlog is now about one question: what happened in all my projects?

### Added

- `--mtimeline`, `--mjson`, `--msummary` and `--mstale` look at all local branches and worktrees, not only at the
  current branch. Name a branch or a range to see less, for example `HEAD`.
- `--mine` shows only your own commits. It uses the email address that is set in each repository.
- `git config --global mgitlog.root ~/projects` sets the folder to search, so `--mroot` is no longer needed every time.
- In a terminal, the output has colours and a pager, like `git log`.
- `--mtimeline` understands `--stat`, `-p`, `--name-only`, `--format`, `--pretty=medium`, `--date` and `--reverse`.
- `--mtimeline --not --remotes` shows what is not pushed yet, also from worktrees without a branch.
- `--mjson` has the short name of the repository in `repo`. The folder is now in `path`.

### Changed

- **Breaking:** `--mtimeline` prints one line per commit. Use `--pretty=medium` for the whole messages.
- **Breaking:** the search goes three folder levels deep instead of one, but no longer into repositories, hidden folders
  and `node_modules`. `--mscandepth 1` now means the direct subfolders.
- `-n` counts for the whole timeline, not for each repository.
- Titles between the logs are on by default. `--mheader never` turns them off.
- Repositories are shown with their path below the searched folder, so two folders named `website` can be told apart.
- The order of the options doesn't matter any more.
- Problems are reported with the names of the repositories, and the exit code is 1 then.

### Fixed

- `git log` options that start with `--m`, such as `--merges` and `--max-count`, ended in an error.
- A path after `--` broke `--mjson`, gave wrong numbers in `--msummary` and was ignored by `--mtimeline`.
- Commits were listed and counted twice if a repository had worktrees.
- `--mexclude` also looked at the folders above the searched one, and could skip everything.
- `--mtimeline` cut the message after the first line of the description, and mixed up commits from the same second.
- `--mtimeline` was slow: 17 seconds for 2,000 commits. Now it needs 0.1.
- Reading many repositories is faster too, most of all on macOS: `--msummary` for 300 of them took 9 seconds, now 1.
- If the folder to search was a repository itself, all others inside were missing, for example its submodules.
- `--mstale` called a repository stale even with new work on another branch.
- Wrong `git log` options were ignored without a message by the overviews.
- Ctrl-C now also stops the running `git log` processes.

### Removed

- **Breaking:** `--mparallelize`. Repositories are always read in parallel, and the output keeps its order.
- `fd` is no longer used. The search is faster without it.

## 1.3.0 - 2026-06-16

### Added

- "Recipes" section in the README: one-line standup, daily activity graph,
  team-activity counts, cross-repo ticket tracking, fzf browsing, stale repos.

### Changed

- **Breaking:** renamed `--minterleave` to `--mtimeline`. The behaviour is
  unchanged; "interleave" was unclear, especially for non-native English
  speakers, and read like a `git merge`.
- Reworded `--help` and the README in plainer language (shorter sentences,
  common words) to make usage easier to read at a glance.

## 1.2.0 - 2026-06-15

### Added

- `--msummary`: one aggregated line per repository (commit count, last activity,
  authors), sorted most-recently-active first. Honors git log filters and needs
  no commit-message conventions.
- `--mstale DURATION`: list repositories whose last commit is older than a given
  age (`30d`, `2w`, `6m`, `1y`, or a bare number of days); repos with no commits
  are reported too. Useful for spotting abandoned services.

## 1.1.0 - 2026-06-15

### Added

- `--minterleave`: merge commits from all repositories into a single stream,
  sorted newest-first by commit date across repos, each tagged with its repo.
- `--mjson`: emit a JSON array of commit objects (requires `jq`), with commit
  text correctly escaped. Replaces the fragile hand-rolled `--pretty` JSON hack.
- Repository discovery now uses [`fd`](https://github.com/sharkdp/fd) when
  available (faster on large trees), falling back to `find`.
- Test suite (bats) and CI (shellcheck + bats).

### Changed

- Parallel mode passes paths/args to `git log` as positional arguments instead
  of interpolating them into a command string, fixing breakage and a command
  injection vector with paths containing spaces or shell metacharacters.
- Commit text with backslashes is now preserved verbatim (`printf` instead of
  `echo -e`).
- `--mroot` tilde expansion no longer uses `eval`.
- Linked worktrees and submodules (which use a `.git` *file*) are now discovered.

### Removed

- **Breaking:** the `MGITLOG_BEFORE_CMD` / `MGITLOG_AFTER_CMD` hooks. For
  running arbitrary commands across repos, use a dedicated multi-repo tool
  (e.g. `mr`, `gita`) or a shell loop; `mgitlog` now focuses on reading logs.

## 1.0.0 - 2024-12-10

### Added

- Initial release
