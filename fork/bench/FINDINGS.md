# Benchmark findings / 基準測試結論

From fork-bench run
[48780242817](https://github.com/raliclo/ugrep/actions/runs/48780242817)
(commit `c6e6102`, ugrep 7.8.5 fork build, corpus `bench-corpus-v1`:
3,000,000 lines, 222,388,890 bytes). The full report, with every timing and
each runner's CPU, cores, memory, OS image and tool versions, is
[`results/ci-48780242817.md`](results/ci-48780242817.md). The numbers below
are medians in seconds; ratios are the other tool's time divided by ugrep's.

出自 fork-bench 執行 48780242817（commit `c6e6102`，ugrep 7.8.5 fork 建置，語料
`bench-corpus-v1`：3,000,000 行、222,388,890 bytes）。完整報告——每個時間，以及每台 runner 的
CPU、核心、記憶體、OS 映像與工具版本——在 `results/ci-48780242817.md`。以下數字是中位數（秒）；
比值是其他工具的時間除以 ugrep 的時間。

## 1. Every tool printed the same text / 每個工具印出相同的文字

On all six platforms, in all twelve cases, every tool's output had the same
sha256 (CRLF read as LF), not only the same number of lines. The speeds below
are therefore for the same answer.

六個平台、十二個案例，每個工具輸出的 sha256 都相同（CRLF 視同 LF），而不只是行數相同。所以以下
的速度比的是同一個答案。

## 2. ugrep against GNU grep / ugrep 對 GNU grep

| Platform | CPU | GNU grep / ugrep, geometric mean | range over 12 cases |
|---|---|---|---|
| linux-x86_64 | Xeon Platinum 8573C | 1.8x | 0.8x (`-v`) .. 4.3x (`-w`) |
| linux-aarch64 | Neoverse-N2 | 1.6x | 0.7x (`-v`) .. 3.9x (`-w`) |
| macos-arm64 | Apple M1 (virtual) | 1.9x | 1.1x (`-v`) .. 3.2x (`-w`) |
| macos-x86_64 | i7-8700B | 2.0x | 0.8x (`-v`) .. 4.8x (`-w`) |
| windows-x86_64 | EPYC 9V45 | 3.2x | 1.5x (`-v`) .. 6.7x (`-w`) |
| windows-arm64 | Cobalt 200 | 14.6x | 7.4x (`-v`) .. 26.0x (no match) |

- ugrep is faster in every case but one: `-v status=200` (print the 1% of
  lines that lack a frequent string), where GNU grep wins on Linux and on
  Intel macOS.
- The largest gap is `-w`: 3.2x to 6.7x outside Windows arm64.
- Windows arm64 is an outlier: GNU grep took about 1.7 s even with no match
  on that runner, but 0.46 s on the Cobalt 100 runner of the same run's other
  job. The cause was not investigated; treat that row as one observation.

- ugrep 除了一個案例外都比較快：`-v status=200`（印出不含某個常見字串的 1% 行），在 Linux 與
  Intel macOS 上 GNU grep 較快。
- 差距最大的是 `-w`：Windows arm64 以外為 3.2 倍到 6.7 倍。
- Windows arm64 是離群值：在那台 runner 上 GNU grep 即使沒有命中也要約 1.7 秒，而同一次執行中
  另一個工作的 Cobalt 100 runner 上只要 0.46 秒。原因未查；那一列只當作一次觀察。

## 3. BSD grep (macOS) / BSD grep（macOS）

macOS's `/usr/bin/grep` (BSD grep 2.6.0-FreeBSD) is 15x slower than ugrep by
geometric mean on both macOS runners: from 4.7x (`-v`) to 41x (a rare
literal). `-i` and alternation take 6 to 8 s, where ugrep takes 0.2 to 0.3 s.
No package manager used here ships BSD grep for Linux or Windows.

macOS 的 `/usr/bin/grep`（BSD grep 2.6.0-FreeBSD）在兩台 macOS runner 上以幾何平均計都比 ugrep 慢
15 倍：從 4.7 倍（`-v`）到 41 倍（罕見的字面字串）。`-i` 與 alternation 要 6 到 8 秒，ugrep 只要
0.2 到 0.3 秒。這裡用到的套件管理器都沒有 Linux 或 Windows 版的 BSD grep。

## 4. PowerShell Select-String (Windows) / PowerShell Select-String（Windows）

| Platform | Select-String / ugrep, geometric mean | range | pwsh startup |
|---|---|---|---|
| windows-x86_64 | 14.4x | 5.9x (`-v`) .. 23x (`-c`) | 0.20 s |
| windows-arm64 | 16.1x | 4.8x (`-v`) .. 53x (`-w`) | 0.18 s |

- Every Select-String time includes starting pwsh (0.2 s); with no match
  it takes about 1 s for 222 MB.
- Its output costs more than its search when it goes to the console: written
  to stdout, each line passes through `Out-Default` and the host one at a
  time, about 35 µs a line (the first run, 48717869255: 27.6 s for 750,000
  lines, 106 s for 3,000,000). The benchmark writes through one buffered
  `StreamWriter` instead, which brought those to 3.3 s and 7.4 s. A user
  typing `Select-String` at a prompt pays the slower figure.

- 每個 Select-String 的時間都包含啟動 pwsh（0.2 秒）；沒有命中時 222 MB 約 1 秒。
- 輸出到 console 時，輸出比搜尋還貴：寫到 stdout 的每一行都要逐一經過 `Out-Default` 與 host，每行
  約 35 微秒（第一次執行 48717869255：75 萬行 27.6 秒、300 萬行 106 秒）。基準測試改經單一個有緩衝
  的 `StreamWriter` 寫出，那兩個數字降為 3.3 秒與 7.4 秒。在提示字元直接打 `Select-String` 的
  使用者付的是較慢的那個數字。

## 5. `> /dev/null` measures nothing on Linux and macOS / `> /dev/null` 在 Linux 與 macOS 上量不到東西

The `<platform> both` jobs time each case with output to a file and to the
null device.

| Platform | `-w ok`, ugrep file / null | GNU grep file / null | third tool file / null |
|---|---|---|---|
| linux-x86_64 | 0.338 / 0.002 | 1.313 / 0.001 | |
| linux-aarch64 | 0.378 / 0.001 | 1.487 / 0.001 | |
| macos-arm64 | 0.344 / 0.004 | 1.807 / 0.006 | BSD 2.951 / 2.425 |
| macos-x86_64 | 0.641 / 0.008 | 3.313 / 0.010 | BSD 5.158 / 4.544 |
| windows-x86_64 | 0.435 / 0.310 | 3.043 / 6.811 | Select-String 6.330 / 6.255 |
| windows-arm64 | 0.456 / 0.330 | 4.278 / 8.058 | Select-String 20.66 / 20.67 |

- On Linux and macOS, GNU grep and ugrep detect a `/dev/null` stdout and stop
  at the first match: 1 to 10 ms for any case with a match. Only the no-match
  case still reads the whole file. BSD grep does not do this.
- On Windows, `NUL` is not detected. ugrep gets a little faster; GNU grep gets
  up to 2.2x slower.
- So a grep benchmark written with `> /dev/null` reports ugrep and GNU grep
  hundreds of times too fast on Linux and macOS, and something else again on
  Windows. Its numbers cannot be compared across platforms.

- 在 Linux 與 macOS 上，GNU grep 與 ugrep 會察覺 stdout 是 `/dev/null`，在第一個命中就停：只要有
  命中就是 1 到 10 毫秒。只有無命中的案例仍會讀完整個檔案。BSD grep 不會這樣。
- 在 Windows 上 `NUL` 不會被察覺。ugrep 稍微變快；GNU grep 最多慢 2.2 倍。
- 所以一個寫 `> /dev/null` 的 grep benchmark，在 Linux 與 macOS 上會把 ugrep 與 GNU grep 量成快了
  數百倍，在 Windows 上又是另一回事。它的數字不能跨平台比較。

## 6. Same runner label, different machine / 同一個 runner 標籤，不同的機器

The two jobs of one platform in this run landed on different CPUs:
linux-x86_64 on a Xeon Platinum 8573C and an EPYC 9V74, windows-x86_64 on an
EPYC 9V45 and an EPYC 7763, windows-arm64 on a Cobalt 200 and a Cobalt 100.
Compare tools within one report, where the machine is the same; between
reports, check the machine table first.

本次執行中，同一平台的兩個工作落在不同 CPU 上：linux-x86_64 是 Xeon Platinum 8573C 與 EPYC
9V74，windows-x86_64 是 EPYC 9V45 與 EPYC 7763，windows-arm64 是 Cobalt 200 與 Cobalt 100。請在
同一份報告內比較工具，那裡機器相同；跨報告比較之前，先看機器資訊表。
