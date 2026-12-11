#!/usr/bin/env bash
# =====================================================================
#  fork/smoke.sh UGREP
#
#  Run the packaged binary against grep on one generated log: every count
#  must equal grep's. On Windows this is the only test (upstream's
#  `make test` needs the autotools build); elsewhere it runs after
#  `make test`, on the binary that goes into the archive.
#  以一份產生的 log 拿要打包的執行檔與 grep 比對：每個計數都必須與 grep 相同。在 Windows 上
#  這是唯一的測試（上游的 `make test` 需要 autotools 建置）；其他平台在 `make test` 之後、
#  對要放進封存的那個執行檔再跑一次。
# =====================================================================
set -euo pipefail
UG=${1:?ugrep binary}
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
awk 'BEGIN {
    split("INFO DEBUG WARN ERROR", lv, " ")
    for (i = 0; i < 200000; i++)
        printf "2026-12-10T00:00:%02d %s worker-%d id=%d status=%d msg=processed, ok\n",
            i % 60, lv[i % 4 + 1], i % 8, i, (i % 97 == 0 ? 500 : 200)
}' > "$W/app.log"

fail=0
check() {   # check LABEL GREP-ARGS... -- UGREP-ARGS...
    local label=$1; shift
    local g=() u=()
    while [ "$1" != -- ]; do g+=("$1"); shift; done; shift
    u=("$@")
    local want got
    # both exit 1 when nothing matches, which is a count of 0, not a failure
    # 沒有命中時兩者都以 1 結束；那是計數 0，不是失敗
    want=$( { LC_ALL=C grep "${g[@]}" "$W/app.log" || [ $? -eq 1 ]; } | wc -l | tr -d ' \r')
    got=$( { "$UG" "${u[@]}" "$W/app.log" || [ $? -eq 1 ]; } | wc -l | tr -d ' \r')
    if [ "$want" = "$got" ]; then echo "ok   $label: $got"
    else echo "FAIL $label: ugrep $got, grep $want"; fail=1; fi
}
check 'fixed string'   -F 'status=500'               -- -F 'status=500'
check 'alternation'    -E 'status=500|ERROR worker-7 ' -- -E 'status=500|ERROR worker-7 '
check 'ignore case'    -i 'error'                    -- -i 'error'
check 'invert'         -v 'status=200'               -- -v 'status=200'
check 'no hit'         -F 'zzzznotthere'             -- -F 'zzzznotthere'
want=$(LC_ALL=C grep -c -F 'status=500' "$W/app.log")
got=$("$UG" -c -F 'status=500' "$W/app.log" | tr -d '\r')
if [ "$want" = "$got" ]; then echo "ok   -c: $got"; else echo "FAIL -c: ugrep $got, grep $want"; fail=1; fi
# The fork's BRE fix: a `$` or `^` inside a basic pattern is a literal, as in
# GNU and BSD grep. Windows runs no `make test`, so this is its only check.
# fork 的 BRE 修正：基本樣式中段的 `$`、`^` 是字元，與 GNU、BSD grep 相同。Windows 不跑
# `make test`，這是它唯一的檢查。
printf 'a$b\na^b\nab\n' > "$W/anchors.txt"
for pat in 'a$b' 'a^b'; do
    want=$(LC_ALL=C grep -c "$pat" "$W/anchors.txt" | tr -d '\r')
    got=$( { "$UG" -G -c "$pat" "$W/anchors.txt" || [ $? -eq 1 ]; } | tr -d '\r')
    if [ "$want" = "$got" ]; then echo "ok   BRE '$pat': $got"
    else echo "FAIL BRE '$pat': ugrep $got, grep $want"; fail=1; fi
done

# An upstream 7.8.5 miss this fork fixes (include/reflex/ranges.h): built
# against libc++ (macOS), `a[A-Z]*PP` did not match aXPP. Checked here on
# every platform, against the packaged binary.
# 上游 7.8.5 的一個漏比對，本 fork 已修（include/reflex/ranges.h）：以 libc++ 建置時（macOS），
# `a[A-Z]*PP` 比對不到 aXPP。在每個平台、對要打包的執行檔檢查。
got=$( { printf 'aXPP\n' | "$UG" -cE 'a[A-Z]*PP' || [ $? -eq 1 ]; } | tr -d '\r')
if [ "$got" = 1 ]; then echo "ok   ERE 'a[A-Z]*PP' on aXPP: 1"
else echo "FAIL ERE 'a[A-Z]*PP' on aXPP: $got, expected 1"; fail=1; fi

# ERE ^ in the middle of a pattern never holds after a character was consumed
# (third fork commit): counted against grep -E on the same lines.
# ERE 樣式中段的 ^ 在吃掉字元之後永不成立（fork 第三個 commit）：對同樣的行與 grep -E 比對計數。
printf 'ab\na^b\nb\n' > "$W/caret.txt"
for pat in 'a^b' 'a*^b' '^b'; do
    want=$( { LC_ALL=C grep -cE "$pat" "$W/caret.txt" || [ $? -eq 1 ]; } | tr -d '\r')
    got=$( { "$UG" -cE "$pat" "$W/caret.txt" || [ $? -eq 1 ]; } | tr -d '\r')
    if [ "$want" = "$got" ]; then echo "ok   ERE '$pat': $got"
    else echo "FAIL ERE '$pat': ugrep $got, grep $want"; fail=1; fi
done

exit $fail
