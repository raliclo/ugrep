# raliclo/ugrep: what this fork adds / 這個 fork 加了什麼

Upstream [Genivia/ugrep](https://github.com/Genivia/ugrep), plus a few commits on
`develop` (the default branch); `git log v7.8.5..develop` lists them. In order:
the build files with the BRE anchor fix; the `reflex::Ranges` fix; the ERE
mid-pattern `^` fix; POSIX and GNU grep syntax in grep mode; the benchmark
(`fork/bench/`); CI on Node.js 24 with pinned actions. Each fix is its own
commit, so one can be dropped on rebase if upstream fixes it. Every other
branch equals upstream's.

上游 Genivia/ugrep，加上 `develop`（預設分支）上的少數幾個 commit；`git log v7.8.5..develop` 會列出。
依序是：建置檔與 BRE 錨點修正；`reflex::Ranges` 修正；ERE 樣式中段 `^` 的修正；grep 模式的 POSIX 與
GNU grep 語法；基準測試（`fork/bench/`）；CI 改用 Node.js 24 並釘住 action。每個修正各自一個 commit，
上游若修好其中一個，rebase 時可以單獨拿掉。其他分支都與上游相同。

## Install / 安裝

```sh
# macOS, Linux: Homebrew, built from source with PCRE2
brew tap raliclo/ugrep https://github.com/raliclo/ugrep
brew trust --tap raliclo/ugrep            # Homebrew 7: third-party taps must be trusted
brew install raliclo/ugrep/ugrep-fork
```

```powershell
# Windows: Scoop, the release zip (x64 or arm64)
scoop bucket add ugrep-fork https://github.com/raliclo/ugrep
scoop install ugrep-fork/ugrep-fork
```

Both are named `ugrep-fork` and conflict with the upstream `ugrep` packages,
which install the same `ugrep` and `ug`. grep mode, with the POSIX and GNU grep
syntax below, needs `--grep` (plus `-G` for a basic regex) or a link to
`ugrep` named `grep`. Both have PCRE2 (`-P`, and back-references such as
`\1` in grep mode): the Homebrew build links it, and the Windows release zip,
which is the Scoop package, has it built in, as upstream's Windows release
does. `Formula/ugrep-fork.rb` and `bucket/ugrep-fork.json`
are this repository's tap and bucket; `fork/update_packages.py vX.Y.Z-fork.N`
points both at a release, and `.github/workflows/fork-packages.yml` installs
them as a user would on macOS, Linux and Windows.

兩者都叫 `ugrep-fork`，與上游的 `ugrep` 套件衝突（都安裝 `ugrep` 與 `ug`）。grep 模式（下述的
POSIX 與 GNU grep 語法）需要 `--grep`（基本正規式再加 `-G`），或一個名為 `grep`、指向 `ugrep` 的
連結。兩者都有 PCRE2（`-P`，以及 grep 模式的回溯參照如 `\1`）：Homebrew 版連結它；Scoop 套件
就是 Windows release 的 zip，PCRE2 已編入，與上游的 Windows release 相同。`Formula/ugrep-fork.rb` 與 `bucket/ugrep-fork.json` 就是本 repo 的
tap 與 bucket；`fork/update_packages.py vX.Y.Z-fork.N` 把兩者指向某個 release，
`.github/workflows/fork-packages.yml` 在 macOS、Linux、Windows 上以使用者的方式安裝它們。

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

### POSIX and GNU grep syntax, ERE `^` / POSIX 與 GNU grep 語法、ERE `^`

POSIX and GNU grep regex syntax, checked case by case against GNU grep 3.12
(`ggrep`) and macOS libc `regcomp`. The `^` row is the third commit on
`develop`; the rest is the fourth.

POSIX 與 GNU grep 的正規式語法，逐一與 GNU grep 3.12（`ggrep`）以及 macOS libc 的 `regcomp`
比對過。`^` 那一列是 `develop` 上的第三個 commit，其餘是第四個。

| Pattern | Before | Now | Where |
|---|---|---|---|
| `-E 'a^b'`, `a*^b`, `x?^a` | `^` held after a character was consumed: matched `ab`, `xa` | `^` is an anchor everywhere in an ERE, as POSIX says | `lib/pattern.cpp`, every mode |
| `-G '*a'`, `^*a`, `\(*a\)` | error | `*` is literal there (POSIX BRE) | `lib/convert.cpp`, every `-G` |
| `-G '\(\)'` | error | matches the empty string (POSIX BRE) | `lib/convert.cpp`, every `-G` |
| `[[:>:]]` | translated to `\<`, start of word | `\>`, end of word | `lib/convert.cpp`, every mode |
| `[\]`, `[\n]`, `[a&&b]` | `\` escaped, `&&` `\|\|` `--` were set operators | `\` and those are ordinary characters (POSIX bracket expression) | grep mode |
| `\(a\)\1`, `(a)\1` | error | matched by PCRE2 when ugrep has it; still an error without PCRE2 (a DFA cannot match a back-reference) | grep mode |
| `-E '*a'`, `^*a`, `{1}a`, `a\|*b` | error | ignored as GNU grep -E does (`^*` is `(^)*`) | grep mode |
| `-E 'a{'`, `a{x}` | error | `{` is literal when it starts no interval | grep mode |
| `a{,2}`, `a\{,2\}` | error | `{0,2}` | grep mode |
| `()`, `(\|a)`, `a\|\|b` | error | the empty alternative matches the empty string | grep mode |
| `-E 'a+?'` | lazy `a+` (`-o` printed `a`) | `(a+)?`, greedy (`-o` prints `aaa`) | grep mode |
| `-G '\{'`, `^\{`, `\+a` | error / repeat | literal at the start, as GNU grep | grep mode |

*grep mode* is ugrep run as `grep`/`egrep` or with `--grep`
(`convert_flag::posix`); without it ugrep keeps its own syntax, so `[\d]`
is still a digit. `tests/verify.sh` has 35 new cases, each expected count
being GNU grep 3.12's; 24 of the 25 grep-mode ones fail against the
unfixed tree.

*grep mode* 指以 `grep`/`egrep` 之名或加 `--grep` 執行的 ugrep（`convert_flag::posix`）；
不在 grep mode 時 ugrep 保留自己的語法，所以 `[\d]` 仍是數字。`tests/verify.sh` 新增 35 個案例，
期望值都是 GNU grep 3.12 的計數；25 個 grep mode 案例中有 24 個在未修正的樹上失敗。

Left as they are / 維持原狀:

- `-o` on `{1}a`, `^*a`, `(^a)+`: GNU grep selects the line, then its regex
  engine prints no match for it. ugrep prints what its line selection matched.
  GNU grep 選中該行，其 regex 引擎卻印不出比對；ugrep 印出它選中該行所依的比對。
- `[[:<:]]`, `[[:>:]]`: GNU grep rejects them; ugrep keeps the BSD meaning.
  GNU grep 拒絕；ugrep 保留 BSD 的意義。
- The macOS release tarball has no PCRE2, so no `-P` and no back-references
  in it; it uses only libraries that ship with macOS. Homebrew's build has
  PCRE2. The Linux and Windows releases have it.
  macOS release tarball 不含 PCRE2，所以它沒有 `-P` 與回溯參照；它只用 macOS 內建的函式庫。
  Homebrew 版有 PCRE2；Linux 與 Windows release 都有。

Benchmark: [`fork/bench/`](bench/README.md), and `fork-bench.yml`.
基準測試：`fork/bench/` 與 `fork-bench.yml`。

## Build files / 建置檔

| File | Does |
|---|---|
| `.github/workflows/fork-release.yml` | builds, tests and packages ugrep on linux, macos and windows, each on x86_64 and arm64, then runs `publish.zsh` |
| `fork/build_unix.sh` | Linux (static) and macOS (system libraries only): configure, make, `make test`, version and linkage checks, `.tar.zst` |
| `fork/build_windows.ps1` | MSVC x64 and arm64 with `cl` (the `msvc/` solution has no ARM64), `.zip` |
| `fork/smoke.sh` | the packaged binary against grep on a generated log |
| `publish.zsh` | publishes the six archives as release `vX.Y.Z-fork.N` |
| `fork/msvc_env.ps1` | MSVC environment for `cl`, in place of `ilammy/msvc-dev-cmd` (Node.js 20 in every release) |
| `.github/workflows/fork-bench.yml`, `fork/bench/` | ugrep vs GNU grep vs BSD grep vs Select-String on six platforms, with machine info; conclusions in `fork/bench/FINDINGS.md` |
| `Formula/ugrep-fork.rb`, `bucket/ugrep-fork.json` | Homebrew formula and Scoop manifest; `fork/update_packages.py` updates them, `.github/workflows/fork-packages.yml` installs and tests them |

## Releases / 發布

Because of the source fix these binaries are not upstream's, so they are not
released under upstream's tag. They are `vX.Y.Z-fork.N`: X.Y.Z is the latest
upstream tag below `develop` (and what `ugrep --version` prints), N counts
this fork's releases of it. CI publishes on every push to `develop` whose tree
is not yet released; a tree already released is built and tested only. A push
that touches only the benchmark, the packages or this file does not run it
(`paths-ignore` in `fork-release.yml`). After a release, run
`python3 -I fork/update_packages.py vX.Y.Z-fork.N` and commit the formula and
manifest. The
release notes list every file that differs from upstream.

因為有原始碼修正，這些執行檔不是上游的，所以不掛在上游的 tag 下，而是 `vX.Y.Z-fork.N`：X.Y.Z
是 `develop` 底下最新的上游 tag（也是 `ugrep --version` 印出的版本），N 是本 fork 對它的第幾次
發布。每次推送到 `develop` 時，若那個 tree 還沒發布過，CI 就發布；已發布過的只建置與測試。只動到
基準測試、套件或本檔的推送不會執行它（`fork-release.yml` 的 `paths-ignore`）。發布之後執行
`python3 -I fork/update_packages.py vX.Y.Z-fork.N`，再提交 formula 與 manifest。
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
