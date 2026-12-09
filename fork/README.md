# raliclo/ugrep: what this fork adds / 這個 fork 加了什麼

Upstream [Genivia/ugrep](https://github.com/Genivia/ugrep), plus **one commit**
on `develop` (the default branch). Every other branch equals upstream's.

上游 Genivia/ugrep，加上 `develop`（預設分支）上的**一個** commit。其他分支都與上游相同。

## Source fix / 原始碼修正

In a basic regex (`-G`, and ugrep run as `grep`) `^` and `$` are anchors only
where POSIX and GNU grep make them anchors -- `^` at the start of the pattern,
after `\(` and after `\|`; `$` at the end, before `\)` and before `\|`.
Elsewhere they are ordinary characters, so `grep 'a$b'` matches the text
`a$b`. Upstream 7.8.5 treats every `^` and `$` as an anchor, so a script
written for GNU grep finds text that ugrep reports absent. The change is in
`lib/convert.cpp`, with nine cases in `tests/verify.sh`; the first fails
against upstream 7.8.5. LinuxCS builds its guest's `/bin/grep` from this
branch.

在基本正規式（`-G`，以及以 `grep` 之名執行的 ugrep）裡，`^` 與 `$` 只在 POSIX 與 GNU grep
視為錨點的位置才是錨點——`^` 在 pattern 開頭、`\(` 之後、`\|` 之後；`$` 在結尾、`\)` 之前、
`\|` 之前。其他位置都是普通字元，所以 `grep 'a$b'` 找得到 `a$b` 這段文字。上游 7.8.5 把每個
`^`、`$` 都當錨點，為 GNU grep 寫的腳本因此找不到 ugrep 說不存在的文字。修改在
`lib/convert.cpp`，`tests/verify.sh` 有九個案例，其中第一個在上游 7.8.5 上會失敗。LinuxCS 的
guest 的 `/bin/grep` 就是用這個分支建的。

## Build files / 建置檔

| File | Does |
|---|---|
| `.github/workflows/fork-release.yml` | builds, tests and packages ugrep on linux, macos and windows, each on x86_64 and arm64, then runs `publish.zsh` |
| `fork/build_unix.sh` | Linux (static) and macOS (system libraries only): configure, make, `make test`, version and linkage checks, `.tar.zst` |
| `fork/build_windows.ps1` | MSVC x64 and arm64 with `cl` (the `msvc/` solution has no ARM64), `.zip` |
| `fork/smoke.sh` | the packaged binary against grep on a generated log |
| `publish.zsh` | publishes the six archives as release `vX.Y.Z-fork.N` |

## Releases / 發布

Because of the source fix these binaries are not upstream's, so they are not
released under upstream's tag. They are `vX.Y.Z-fork.N`: X.Y.Z is the latest
upstream tag below `develop` (and what `ugrep --version` prints), N counts
this fork's releases of it. CI publishes on every push to `develop` whose tree
is not yet released; a tree already released is built and tested only. The
release notes list every file that differs from upstream.

因為有原始碼修正，這些執行檔不是上游的，所以不掛在上游的 tag 下，而是 `vX.Y.Z-fork.N`：X.Y.Z
是 `develop` 底下最新的上游 tag（也是 `ugrep --version` 印出的版本），N 是本 fork 對它的第幾次
發布。每次推送到 `develop` 時，若那個 tree 還沒發布過，CI 就發布；已發布過的只建置與測試。
release notes 會列出每一個與上游不同的檔案。

## Moving to a new upstream release / 換到新的上游版本

```sh
git fetch upstream --tags            # upstream = https://github.com/Genivia/ugrep
git rebase v7.8.6                    # may conflict only in lib/convert.cpp or tests/verify.sh
git push --force-with-lease origin develop
```

CI then publishes `v7.8.6-fork.1`. If upstream has fixed the anchors itself,
drop those two files' hunks during the rebase. Upstream's own workflows
(`c-cpp`, `codeql`, `autobuild-static`, `winget`) are disabled in this
repository's Actions settings rather than edited, so they never conflict.

接著 CI 會發布 `v7.8.6-fork.1`。如果上游自己修好了錨點，rebase 時就把那兩個檔案的修改拿掉。
上游自己的 workflow 是在本 repo 的 Actions 設定裡停用，而不是改檔，所以永遠不會衝突。

Do not open pull requests upstream from this branch: Genivia/ugrep's
CONTRIBUTING.md does not accept content from AI tools, which wrote this.
不要從這個分支對上游開 PR：Genivia/ugrep 的 CONTRIBUTING.md 不接受來自 AI 工具的內容，而這些正是。
