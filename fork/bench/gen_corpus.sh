#!/usr/bin/env bash
# =====================================================================
#  fork/bench/gen_corpus.sh OUT
#
#  Write the benchmark corpus: 3,000,000 log lines (about 212 MB), the
#  same line format fork/smoke.sh uses. CI does not run this: it downloads
#  the published copy (release bench-corpus-v1) and checks its sha256
#  against fork/bench/corpus.sha256, so every platform reads the same bytes.
#  This script documents how that file was made and rebuilds it offline.
#  寫出基準測試語料：3,000,000 行 log（約 212 MB），行格式與 fork/smoke.sh 相同。CI 不執行
#  本腳本，而是下載已發布的那一份（release bench-corpus-v1），並以 fork/bench/corpus.sha256
#  核對 sha256，讓每個平台讀到的位元組都相同。本腳本記錄該檔如何產生，也可離線重建。
# =====================================================================
set -euo pipefail
OUT=${1:?output file}
LC_ALL=C awk 'BEGIN {
    split("INFO DEBUG WARN ERROR", lv, " ")
    for (i = 0; i < 3000000; i++)
        printf "2026-12-10T00:00:%02d %s worker-%d id=%d status=%d msg=processed, ok\n",
            i % 60, lv[i % 4 + 1], i % 8, i, (i % 97 == 0 ? 500 : 200)
}' > "$OUT"
