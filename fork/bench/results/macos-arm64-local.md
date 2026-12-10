## macos-arm64 (local Mac, not CI)

| Machine | |
|---|---|
| CPU | Apple M4 |
| Cores (physical / logical) | 10 / 10 |
| Memory | 16.0 GiB |
| OS | macOS 27.3 (26C60) |
| Locale | en_US.UTF-8 |
| Corpus | app.log, 222388890 bytes, sha256 `133c7b4e922fc0965607fe1c3ec4d4ead11841000d9b4d5f2a4a6e1aa22fdc91` |
| ugrep | `ugrep 7.8.5 aarch64-apple-darwin27.3.0 +neon/AArch64; -z:zlib,bzip2,7z,tar/pax/cpio/zip` |
| gnu-grep | `ggrep (GNU grep) 3.12` |
| bsd-grep | `grep (BSD grep, GNU compatible) 2.6.0-FreeBSD` |
| Date (UTC) | 2026-12-10T02:56:16Z |

Median of 5 runs after one warm-up, seconds (output lines in parentheses).

| Case | Arguments | ugrep | gnu-grep | bsd-grep |
|---|---|---|---|---|
| literal, rare | `-F status=500` | 0.027 (30928) | 0.065 (30928) | 0.759 (30928) |
| literal, frequent | `-F ERROR` | 0.061 (750000) | 0.105 (750000) | 0.521 (750000) |
| ignore case | `-i error` | 0.076 (750000) | 0.145 (750000) | 2.297 (750000) |
| alternation -E | `-E status=500\|ERROR worker-7 ` | 0.081 (402062) | 0.137 (402062) | 2.332 (402062) |
| class and star -E | `-E id=[0-9]*99 ` | 0.095 (30000) | 0.154 (30000) | 1.213 (30000) |
| BRE -G | `-G worker-[3-5] id=[0-9]*7 ` | 0.094 (150000) | 0.169 (150000) | 1.108 (150000) |
| interval -E | `-E id=[0-9]{6}9 ` | 0.096 (200000) | 0.163 (200000) | 1.011 (200000) |
| word -w | `-w ok` | 0.160 (3000000) | 0.862 (3000000) | 1.405 (3000000) |
| invert -v | `-v status=200` | 0.094 (30928) | 0.100 (30928) | 0.485 (30928) |
| count -c | `-c -E WARN worker-[0-3]` | 0.038 (1) | 0.085 (1) | 0.418 (1) |
| only matching -o | `-o -E id=[0-9]+5 ` | 0.106 (299999) | 0.254 (299999) | 1.564 (299999) |
| no match | `-F zzzznotthere` | 0.024 (0) | 0.044 (0) | 0.244 (0) |
