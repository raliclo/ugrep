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
# =====================================================================
set -euo pipefail

PLAT=${1:?platform}
VERSION=${2:?version}
OUT=${3:?outdir}
NAME=${4:-$VERSION}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

# upstream build.sh's order: automake must not think the generated files are stale
# 與上游 build.sh 相同的順序：不讓 automake 以為產生的檔案過期
touch aclocal.m4 Makefile.am lib/Makefile.am src/Makefile.am
sleep 1
touch config.h.in Makefile.in lib/Makefile.in src/Makefile.in
sleep 1
touch configure

case $(uname -s) in
    Linux)
        ./configure --enable-static --without-brotli --without-bzip3
        ;;
    Darwin)
        ./configure --without-pcre2 --without-lzma --without-lz4 --without-zstd \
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
