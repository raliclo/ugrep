# Homebrew formula for the raliclo/ugrep fork: POSIX and GNU grep syntax in grep
# mode, and ^ never matching mid-line. Built from source, linked against
# Homebrew's PCRE2, so back-references (\1) work in grep mode on macOS too.
# Updated by fork/update_packages.py for each v*-fork.N release.
#
#   brew tap raliclo/ugrep https://github.com/raliclo/ugrep
#   brew trust --tap raliclo/ugrep            # Homebrew 7: third-party taps must be trusted
#   brew install raliclo/ugrep/ugrep-fork
#
# raliclo/ugrep fork 的 Homebrew formula：grep 模式支援 POSIX 與 GNU grep 語法，且 ^ 不會在
# 行中命中。從原始碼建置並連結 Homebrew 的 PCRE2，所以 macOS 上 grep 模式的回溯參照（\1）也能用。
# 每個 v*-fork.N release 由 fork/update_packages.py 更新。
class UgrepFork < Formula
  desc "Ultra fast grep (raliclo fork: POSIX/GNU grep syntax in grep mode)"
  homepage "https://github.com/raliclo/ugrep"
  url "https://github.com/raliclo/ugrep/archive/refs/tags/v7.8.5-fork.7.tar.gz"
  version "7.8.5-fork.7"
  sha256 "c1a5f2f7cebdac51102633bfdf60289c3344c2e14145c3c3dbfcf8f2a26b933f"
  license "BSD-3-Clause"
  head "https://github.com/raliclo/ugrep.git", branch: "develop"

  depends_on "brotli"
  depends_on "lz4"
  depends_on "pcre2"
  depends_on "xz"
  depends_on "zstd"

  uses_from_macos "bzip2"
  uses_from_macos "zlib"

  conflicts_with "ugrep", because: "both install `ug` and `ugrep` binaries"

  def install
    # a source tarball gives every file one mtime; keep automake from regenerating
    # 原始碼壓縮檔中所有檔案的 mtime 相同；不讓 automake 重新產生檔案
    touch %w[aclocal.m4 Makefile.am lib/Makefile.am src/Makefile.am]
    sleep 1
    touch %w[config.h.in Makefile.in lib/Makefile.in src/Makefile.in]
    sleep 1
    touch "configure"
    # --version says 7.8.5-fork.N, as the release binaries do; the tag's source keeps upstream's 7.8.5
    # --version 印出 7.8.5-fork.N，與 release 執行檔相同；tag 的原始碼仍是上游的 7.8.5
    inreplace %w[src/ugrep.hpp src/ugrep-indexer.cpp], /^#define UGREP_VERSION "[^"]*"$/,
              "#define UGREP_VERSION \"#{version}\""
    system "./configure", "--disable-silent-rules", "--without-bzip3", *std_configure_args
    system "make"
    system "make", "install"
  end

  test do
    (testpath/"t.txt").write("a^b\nabab\nx\\y\nHello World!\n")
    assert_match(/^ugrep #{Regexp.escape(version.to_s)} /, shell_output("#{bin}/ugrep --version"))
    assert_match "Hello World!", shell_output("#{bin}/ug Hello #{testpath}/t.txt")
    # the fork: ERE ^ never matches mid-line (upstream 7.8.5 prints 1)
    # fork 的修正：ERE 的 ^ 不在行中命中（上游 7.8.5 印出 1）
    assert_equal "0", shell_output("#{bin}/ugrep -E -c 'a^b' #{testpath}/t.txt", 1).strip
    # grep mode: a BRE back-reference goes to PCRE2 (--grep keeps ERE unless -G, unlike a link named grep)
    # grep 模式：BRE 的回溯參照交給 PCRE2（--grep 未加 -G 時仍是 ERE，與名為 grep 的連結不同）
    assert_equal "1", shell_output("#{bin}/ugrep --grep -G -c '\\(ab\\)\\1' #{testpath}/t.txt").strip
    # grep mode: a backslash in a bracket expression is literal (POSIX); ugrep's own syntax rejects [\]
    # grep 模式：方括號內的反斜線是字面字元（POSIX）；ugrep 自己的語法不接受 [\]
    assert_equal "1", shell_output("#{bin}/ugrep --grep -c '[\\]' #{testpath}/t.txt").strip
  end
end
