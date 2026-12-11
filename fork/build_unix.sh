#!/usr/bin/env bash
# =====================================================================
#  fork/build_unix.sh PLATFORM VERSION OUTDIR [NAME]
#
#  Build, test and package ugrep on Linux or macOS for this fork's
#  release. VERSION is what the binary must print (upstream's X.Y.Z); NAME
#  (default VERSION) names the archive, e.g. 7.8.5-fork.1. Writes
#  OUTDIR/ugrep-NAME-PLATFORM.tar.zst and its .sha256.
#  在 Linux 或 macOS 上為本 fork 的 release 建置、測試並打包 ugrep。VERSION 是執行檔必須印出
#  的版本（上游的 X.Y.Z）；NAME（預設同 VERSION）用來命名封存，例如 7.8.5-fork.1。
#  寫出 OUTDIR/ugrep-NAME-PLATFORM.tar.zst 與其 .sha256。
#
#  Linux: --enable-static, so the binary runs on any distribution of the
#  same architecture (Buildroot guests included) without shared libraries.
#  macOS: static linking is not possible; only libraries that ship with macOS
#  (zlib, bzip2) are used, and the dependency check below refuses anything
#  from Homebrew, which a machine without Homebrew would not have.
#  Linux：--enable-static，同一架構的任何發行版（含 Buildroot guest）都能直接執行，不需
#  共享函式庫。macOS：無法靜態連結；只用 macOS 內建的函式庫（zlib、bzip2），下面的相依檢查
#  拒絕任何來自 Homebrew 的函式庫——沒裝 Homebrew 的機器上不會有它們。
#
#  PCRE2 (-P, and back-references in grep mode) on both: the release named
#  in fork/pcre2.sha256, checked against it and built here as a static
#  library with JIT, so Linux, macOS and Windows carry the same PCRE2 and
#  the macOS binary still links nothing outside macOS.
#  兩者都帶 PCRE2（-P，以及 grep 模式的回溯參照）：fork/pcre2.sha256 指名的 release，依它
#  核對、在此建成帶 JIT 的靜態函式庫，所以 Linux、macOS、Windows 帶的是同一版 PCRE2，而 macOS
#  執行檔仍不連結 macOS 以外的任何東西。
# =====================================================================
set -euo pipefail

PLAT=${1:?platform}
VERSION=${2:?version}
OUT=${3:?outdir}
NAME=${4:-$VERSION}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

# PCRE2, from the pinned release, into a private prefix outside the tree
# PCRE2，取自釘住的 release，安裝到樹外的私有 prefix
root=$(pwd)
pcre2_tar=$(awk '{print $2}' fork/pcre2.sha256)
pcre2_dir=${pcre2_tar%.tar.bz2}
work=$(mktemp -d)
pcre2=$work/pcre2
curl -fsSL -o "$work/$pcre2_tar" "https://github.com/PCRE2Project/pcre2/releases/download/$pcre2_dir/$pcre2_tar"
if command -v sha256sum >/dev/null; then (cd "$work" && sha256sum -c "$root/fork/pcre2.sha256")
else (cd "$work" && shasum -a 256 -c "$root/fork/pcre2.sha256"); fi
tar -xjf "$work/$pcre2_tar" -C "$work"
(cd "$work/$pcre2_dir" &&
    ./configure --prefix="$pcre2" --disable-shared --enable-static --enable-jit \
                --disable-pcre2grep-libz --disable-pcre2grep-libbz2 >/dev/null &&
    make -j4 >/dev/null && make install >/dev/null)
test -f "$pcre2/lib/libpcre2-8.a" || { echo "build_unix.sh: PCRE2 built no libpcre2-8.a" >&2; exit 1; }

# upstream build.sh's order: automake must not think the generated files are stale
# 與上游 build.sh 相同的順序：不讓 automake 以為產生的檔案過期
touch aclocal.m4 Makefile.am lib/Makefile.am src/Makefile.am
sleep 1
touch config.h.in Makefile.in lib/Makefile.in src/Makefile.in
sleep 1
touch configure

case $(uname -s) in
    Linux)
        ./configure --enable-static --with-pcre2="$pcre2" --without-brotli --without-bzip3
        ;;
    Darwin)
        ./configure --with-pcre2="$pcre2" --without-lzma --without-lz4 --without-zstd \
                    --without-brotli --without-bzip3
        ;;
    *) echo "build_unix.sh: unsupported system $(uname -s)" >&2; exit 2 ;;
esac

make -j4
make test

line=$(bin/ugrep --version | head -1)
echo "$line"
case $line in
    "ugrep $VERSION "*) ;;
    *) echo "build_unix.sh: the binary says '$line', expected ugrep $VERSION" >&2; exit 1 ;;
esac
# PCRE2 must be in, and must answer: -P, and a grep-mode back-reference.
# PCRE2 必須在裡面，而且要能回答：-P，以及 grep 模式的回溯參照。
case $line in
    *-P:pcre2*) ;;
    *) echo "build_unix.sh: the binary says '$line', expected -P:pcre2" >&2; exit 1 ;;
esac
printf 'abab\nabba\nx1y\n' > "$work/probe.txt"
expect() {
    local want=$1; shift
    local got
    got=$(bin/ugrep "$@" "$work/probe.txt" | head -1) || true
    [ "$got" = "$want" ] || { echo "build_unix.sh: ugrep $*: '$got', expected $want" >&2; exit 1; }
}
expect 1 -P -c '\d'
expect 1 --grep -G -c '\(ab\)\1'
expect 1 --grep -E -c '(b)\1'

case $(uname -s) in
    Linux)
        # A static binary has no dynamic section; `file` says so.
        # 靜態執行檔沒有動態段；`file` 會這樣說。
        file bin/ugrep
        file bin/ugrep | grep -q 'statically linked' || { echo "build_unix.sh: bin/ugrep is not static" >&2; exit 1; }
        ;;
    Darwin)
        otool -L bin/ugrep
        bad=$(otool -L bin/ugrep | tail -n +2 | awk '{print $1}' | grep -v -e '^/usr/lib/' -e '^/System/' || true)
        [ -z "$bad" ] || { echo "build_unix.sh: bin/ugrep links outside macOS: $bad" >&2; exit 1; }
        ;;
esac

name=ugrep-$NAME-$PLAT
stage=$(mktemp -d)
mkdir -p "$stage/$name"
cp -L bin/ugrep bin/ug bin/ugrep-indexer "$stage/$name/"
cp man/ugrep.1 man/ugrep-indexer.1 LICENSE.txt README.md "$stage/$name/"
# fixed order, owner and mode, so the archive carries nothing of the runner
# 固定順序、擁有者與權限，封存裡不帶 runner 的資訊
chmod 755 "$stage/$name"/ugrep "$stage/$name"/ug "$stage/$name"/ugrep-indexer
if tar --version 2>/dev/null | grep -q 'GNU tar'; then
    tar -C "$stage" --owner=0 --group=0 --numeric-owner --sort=name -cf - "$name"
else
    tar -C "$stage" --uid 0 --gid 0 -cf - "$name"
fi | zstd -q -19 -T0 -o "$OUT/$name.tar.zst" -f
rm -rf "$stage"

cd "$OUT"
if command -v sha256sum >/dev/null; then sum=$(sha256sum "$name.tar.zst" | awk '{print $1}')
else sum=$(openssl dgst -sha256 -r "$name.tar.zst" | awk '{print $1}'); fi
echo "$sum  $name.tar.zst" > "$name.tar.zst.sha256"
cat "$name.tar.zst.sha256"
