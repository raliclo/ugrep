# Benchmark: ugrep vs GNU grep vs BSD grep / 基準測試

`bench.py` times ugrep, GNU grep and BSD grep on one corpus and writes the
machine it ran on beside the timings, so two reports can be compared.
CI runs it on six platforms (`.github/workflows/fork-bench.yml`); the
`bench-report` artifact of a run puts them side by side.
What the runs so far show is summed up in [`FINDINGS.md`](FINDINGS.md).
Editing `FINDINGS.md`, this README or `results/` starts no CI run; any
other change under `fork/bench/` does.

`bench.py` 在同一份語料上計時 ugrep、GNU grep 與 BSD grep，並把執行的機器資訊與時間寫在一起，
讓兩份報告可以比較。CI 在六個平台上執行（`.github/workflows/fork-bench.yml`）；每次執行的
`bench-report` artifact 把它們並排。
到目前為止的結論整理在 [`FINDINGS.md`](FINDINGS.md)。
修改 `FINDINGS.md`、本 README 或 `results/` 不會觸發 CI；`fork/bench/` 下其他檔案的修改會。

## Corpus / 語料

3,000,000 log lines, 222,388,890 bytes, made by `gen_corpus.sh`, published as
release [`bench-corpus-v1`](https://github.com/raliclo/ugrep/releases/tag/bench-corpus-v1)
(`bench-corpus-v1.tar.zst`, 2.5 MB). CI downloads that file and checks both it
and the extracted `app.log` against `corpus.sha256`, so every platform reads
the same bytes.

3,000,000 行 log，222,388,890 bytes，由 `gen_corpus.sh` 產生，發布為 release
`bench-corpus-v1`（`bench-corpus-v1.tar.zst`，2.5 MB）。CI 下載該檔，並以 `corpus.sha256`
核對它與解開的 `app.log`，讓每個平台讀到相同的位元組。

```sh
curl -fsSLO https://github.com/raliclo/ugrep/releases/download/bench-corpus-v1/bench-corpus-v1.tar.zst
zstd -dc bench-corpus-v1.tar.zst | tar -xf -
shasum -a 256 -c /path/to/fork/bench/corpus.sha256      # Linux: sha256sum -c
```

## The greps / 各平台的 grep

| Platform | GNU grep | BSD grep |
|---|---|---|
| macOS | `brew install grep` (as `ggrep`) | `/usr/bin/grep`, part of macOS |
| Linux | the distribution's `/usr/bin/grep` (`apt-get install grep`) | none packaged |
| Windows | `scoop install grep` | none packaged |

No package manager used here -- apt, Homebrew, Scoop, winget -- ships BSD
grep for Linux or Windows, so those reports have no BSD column rather than
something else under its name. winget's only grep is `GnuWin32.Grep` 2.5.4
(2009); it is not used, Scoop's GNU grep is current.
On Windows the timing uses Scoop's real `grep.exe`, not its shim, which would
add a process to every run.

這裡用到的套件管理器（apt、Homebrew、Scoop、winget）都沒有 Linux 或 Windows 版的 BSD grep，
所以那些報告沒有 BSD 欄，而不是拿別的東西頂替。winget 唯一的 grep 是 `GnuWin32.Grep` 2.5.4
（2009 年），不使用；Scoop 的 GNU grep 是新版。Windows 上計時用的是 Scoop 真正的 `grep.exe`，
不是它的 shim——shim 會讓每次執行多一個行程。

## PowerShell Select-String (Windows) / PowerShell Select-String（Windows）

On Windows the report has a `select-string` column too: PowerShell's
built-in `Select-String`, which is what a Windows user has without installing
anything. Each case is written in its syntax in `CASES` (`-SimpleMatch` for
`-F`, `-CaseSensitive` wherever grep is case-sensitive, `-NotMatch` for `-v`,
`\bok\b` for `-w ok`, `Measure-Object` for `-c`, `-AllMatches` and
`Matches.Value` for `-o`), and its line count must agree like any other tool's.
Each timing includes starting `pwsh`; the machine table gives that cost alone.
The lines are written to the output file through one buffered
`System.IO.StreamWriter`, not to stdout. Written to stdout, every line goes
through `Out-Default` and the console host one at a time, about 35 µs a line:
run 48717869255 took 27.6 s for 750,000 lines and 106 s for 3,000,000, while
the search itself takes about 1 s. That measures the host, not `Select-String`.

Windows 報告另有 `select-string` 欄：PowerShell 內建的 `Select-String`，是 Windows 使用者
不裝任何東西就有的工具。每個案例在 `CASES` 裡以它的語法寫成（`-F` 對應 `-SimpleMatch`、grep
區分大小寫處都加 `-CaseSensitive`、`-v` 對應 `-NotMatch`、`-w ok` 寫成 `\bok\b`、`-c` 用
`Measure-Object`、`-o` 用 `-AllMatches` 與 `Matches.Value`），它的輸出行數和其他工具一樣必須
一致。每次計時都包含啟動 `pwsh`；機器資訊表另列單獨啟動的成本。輸出經由單一個有緩衝的
`System.IO.StreamWriter` 寫進輸出檔，而不是 stdout。寫到 stdout 時每一行都要逐一經過
`Out-Default` 與 console host，每行約 35 微秒：run 48717869255 中 75 萬行花了 27.6 秒、300 萬行
106 秒，而搜尋本身約 1 秒。那量的是 host，不是 `Select-String`。

```powershell
python -I fork/bench/bench.py --corpus bench-corpus-v1/app.log `
    --tool ugrep=fork-obj/ugrep.exe --tool gnu-grep=C:/path/to/grep.exe `
    --select-string (Get-Command pwsh).Source --runs 5 --md out.md
```

## Running it / 執行

```sh
python3 -I fork/bench/bench.py --corpus bench-corpus-v1/app.log \
    --tool ugrep=bin/ugrep --tool gnu-grep=$(command -v ggrep) --tool bsd-grep=/usr/bin/grep \
    --locale en_US.UTF-8 --runs 5 --json out.json --md out.md
```

Every case runs once to warm the page cache, then `--runs` times; the report
gives the median. Output goes to a file, not `/dev/null`: GNU grep and ugrep
both stop at the first match when stdout is `/dev/null`, which measures
nothing (a first run here timed ugrep at 5 ms for 212 MB that way). The tools
must print the same number of lines for every case, or the case is marked
MISMATCH and the script exits 1.

每個案例先跑一次暖身（讓語料進入 page cache），再跑 `--runs` 次，報告取中位數。輸出寫進檔案
而不是 `/dev/null`：stdout 是 `/dev/null` 時 GNU grep 與 ugrep 都在第一個命中就停，量不到東西
（這裡第一次就這樣把 ugrep 量成 212 MB 只要 5 ms）。每個案例各工具印出的行數必須相同，否則標為
MISMATCH，腳本以 1 結束。

## File vs null device / 檔案 vs null 裝置

`--sink both` times every case twice per tool: output to a file, and output
to the null device (`/dev/null`, `NUL` on Windows), as a benchmark written with
`> /dev/null` would run it. CI runs it as a second job per platform
(`<platform> both`, 3 runs). Line counts and MISMATCH come from the file runs;
nothing can be counted on the null device. On the local Mac (Apple M4, full
corpus), GNU grep and ugrep took about 3 ms on `/dev/null` for any case with a
match, against 26 ms to 1 s to a file, while BSD grep took the same time
either way.

`--sink both` 讓每個工具的每個案例跑兩種：輸出到檔案，以及輸出到 null 裝置（`/dev/null`，
Windows 上是 `NUL`），也就是寫 `> /dev/null` 的 benchmark 的跑法。CI 在每個平台另開一個工作跑它
（`<platform> both`，3 次）。行數與 MISMATCH 只看輸出到檔案的那幾次：null 裝置上數不到東西。在本機
Mac（Apple M4、完整語料）上，只要有命中，GNU grep 與 ugrep 輸出到 `/dev/null` 都約 3 毫秒，輸出到
檔案則是 26 毫秒到 1 秒；BSD grep 兩種時間相同。

## What the machine section records / 機器資訊記錄了什麼

CPU model, physical and logical cores, memory, OS and kernel, GitHub runner
image (`ImageOS`, `ImageVersion`), locale, UTC date, each tool's
`--version`, and the corpus sha256. CI runners are shared virtual machines:
compare tools within one report, and treat differences between runs of the
same runner as noise until they repeat.

CPU 型號、實體與邏輯核心數、記憶體、OS 與 kernel、GitHub runner 映像（`ImageOS`、
`ImageVersion`）、locale、UTC 日期、各工具的 `--version`，以及語料的 sha256。CI runner 是共用
的虛擬機：請在同一份報告內比較工具；同一種 runner 不同次執行之間的差異，在重複出現之前都當作雜訊。

## One result / 一份結果

`results/macos-arm64-local.md`: an Apple M4 Mac, not a CI runner, with the
ugrep of this branch built without PCRE2 (as the macOS release is).

`results/macos-arm64-local.md`：一台 Apple M4 Mac（不是 CI runner），ugrep 為本分支、不含 PCRE2
的建置（與 macOS release 相同）。
