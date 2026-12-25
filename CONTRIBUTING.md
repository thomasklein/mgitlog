# Contributing

Bug reports and ideas are welcome as [issues](https://github.com/thomasklein/mgitlog/issues). For a bug, please add the
command, what you expected, and your versions of `git` and `bash`.

## Change something

Everything is in `mgitlog.sh`. It has to work with the old Bash 3.2 and the BSD tools of macOS as well as on Linux.

```bash
brew install bats-core shellcheck   # or: sudo apt install bats shellcheck
shellcheck mgitlog.sh install.sh
bats test
```

The tests create their own repositories in a temporary folder. They never touch yours.

For a pull request, please add a test and a line in the [changelog](CHANGELOG.md). GitHub runs all tests on Linux and
macOS.
