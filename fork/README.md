# raliclo/ugrep: what this fork adds / 這個 fork 加了什麼

Upstream [Genivia/ugrep](https://github.com/Genivia/ugrep), plus **three commits**
on `develop` (the default branch): the build files with the BRE anchor fix,
the `reflex::Ranges` fix, then the ERE mid-pattern `^` fix. Every other branch equals upstream's.

上游 Genivia/ugrep，加上 `develop`（預設分支）上的**三個** commit：建置檔與 BRE 錨點修正、
`reflex::Ranges` 修正，接著是 ERE 樣式中段 `^` 的修正。其他分支都與上游相同。

## Source fixes / 原始碼修正

### BRE anchors / BRE 錨點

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

### Range lookups that depend on the C++ library / 依 C++ 函式庫而不同的範圍查找

`reflex::Ranges` (`include/reflex/ranges.h`) looked up the first range
overlapping `[lo,hi]` with `std::set::find`/`lower_bound` keyed on `[lo,hi]`
itself. Such a key can overlap two stored ranges, so it compares equivalent to
both while they are not equivalent to each other -- not a strict weak
ordering, and undefined for the standard library. libstdc++ happened to return
the first range; libc++ (macOS) returns the first equivalent node it meets, and
the merge that follows left a range behind. So built on macOS,
`ugrep -E 'a[A-Z]*PP'` did not match `aXPP` (the DFA cut's lookback set came
out `A..O` instead of `A..Z`). The lookup now uses the point key `[lo,lo]`,
which is equivalent to at most one stored range. `tests/verify.sh` has six
`-E` cases; they fail against the unfixed header built with Apple clang.

`reflex::Ranges`（`include/reflex/ranges.h`）以 `[lo,hi]` 本身為鍵，用 `std::set::find`／`lower_bound`
找第一個重疊的範圍。這樣的鍵可能同時與兩個已存的範圍重疊，於是它與兩者都「等價」，而那兩者彼此
並不等價——這不是嚴格弱序，對標準函式庫而言結果未定義。libstdc++ 碰巧回傳第一個範圍；libc++
（macOS）回傳它最先遇到的等價節點，接下來的合併就漏掉了一個範圍。因此在 macOS 上建置時，
`ugrep -E 'a[A-Z]*PP'` 比對不到 `aXPP`（DFA cut 的 lookback 集合是 `A..O` 而不是 `A..Z`）。查找
現在改用單點鍵 `[lo,lo]`，它最多只與一個已存範圍等價。`tests/verify.sh` 有六個 `-E` 案例；以 Apple
clang 建置未修正的標頭時它們會失敗。

### ERE `^` in the middle of a pattern / ERE 樣式中段的 `^`

In an ERE, `^` is an anchor wherever it appears, so `a^b` can never match and
`a*^b` matches only `b` at the start of a line (POSIX, GNU and BSD grep -E).
ugrep's matchers test `^` against where the match started, so after `a` was
consumed `^` still held: `a^b` matched `ab`. `lib/pattern.cpp` now drops every
followpos edge from a position that consumes a non-newline character to a
mid-pattern `^`; leading anchors and positions that may consume `\n` are left
alone. Taken from the `^` part of 499973a on branch `gnu-grep-compatibility`,
without that commit's grep-mode syntax changes. `tests/verify.sh` has four
`-E` cases with GNU grep's counts; they fail against the unfixed tree.

ERE 裡 `^` 在任何位置都是錨點，所以 `a^b` 永遠比對不到，`a*^b` 只比對行首的 `b`（POSIX、GNU 與
BSD grep -E）。ugrep 的 matcher 以比對起點判斷 `^`，吃掉 `a` 之後 `^` 仍成立：`a^b` 會比對到
`ab`。`lib/pattern.cpp` 現在刪除「從吃掉非換行字元的位置到樣式中段 `^`」的每條 followpos 邊；開頭的
錨點與可能吃到 `\n` 的位置不動。取自 `gnu-grep-compatibility` 分支上 499973a 的 `^` 部分，不含該 commit
的 grep 模式語法修改。`tests/verify.sh` 有四個 `-E` 案例，期望值是 GNU grep 的計數；對未修正的樹會失敗。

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
git rebase v7.8.6                    # may conflict only in lib/convert.cpp, include/reflex/ranges.h or tests/verify.sh
git push --force-with-lease origin develop
```

CI then publishes `v7.8.6-fork.1`. If upstream has fixed either bug itself,
drop that fix's hunks during the rebase. Upstream's own workflows
(`c-cpp`, `codeql`, `autobuild-static`, `winget`) are disabled in this
repository's Actions settings rather than edited, so they never conflict.

接著 CI 會發布 `v7.8.6-fork.1`。如果上游自己修好了其中一個 bug，rebase 時就把那個 commit 拿掉。
上游自己的 workflow 是在本 repo 的 Actions 設定裡停用，而不是改檔，所以永遠不會衝突。

Do not open pull requests upstream from this branch: Genivia/ugrep's
CONTRIBUTING.md does not accept content from AI tools, which wrote this.
不要從這個分支對上游開 PR：Genivia/ugrep 的 CONTRIBUTING.md 不接受來自 AI 工具的內容，而這些正是。
