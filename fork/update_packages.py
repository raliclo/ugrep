#!/usr/bin/env python3
"""fork/update_packages.py -- point the Homebrew formula and Scoop manifest at a release.

    python3 -I fork/update_packages.py v7.8.5-fork.4

Rewrites Formula/ugrep-fork.rb and bucket/ugrep-fork.json for TAG: version,
URLs, and hashes. The formula builds from the tag's source tarball, whose
sha256 is computed here from the download; the manifest uses the Windows zips,
whose sha256 is read from the .sha256 file published beside each one, and is
then checked against the zip itself. Run it after fork-release.yml has
published TAG, then commit both files on develop.

將 Homebrew formula 與 Scoop manifest 指向 TAG 這個 release：版本、URL 與雜湊。formula 從該
tag 的原始碼壓縮檔建置，其 sha256 由此處下載後計算；manifest 使用 Windows zip，其 sha256 讀自
每個 zip 旁發布的 .sha256 檔，再與 zip 本身核對。在 fork-release.yml 發布 TAG 之後執行，然後把
兩個檔案提交到 develop。
"""
import hashlib
import json
import os
import re
import sys
import urllib.request

REPO = "https://github.com/raliclo/ugrep"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FORMULA = os.path.join(ROOT, "Formula", "ugrep-fork.rb")
MANIFEST = os.path.join(ROOT, "bucket", "ugrep-fork.json")
ARCHES = {"64bit": "windows-x86_64", "arm64": "windows-arm64"}


def fetch(url):
    with urllib.request.urlopen(url, timeout=120) as r:
        return r.read()


def sub1(pattern, repl, text):
    out, n = re.subn(pattern, repl, text, flags=re.M)
    if n != 1:
        sys.exit("update_packages.py: %r matched %d times in the formula, expected 1" % (pattern, n))
    return out


def main():
    if len(sys.argv) != 2 or not re.fullmatch(r"v\d+\.\d+\.\d+-fork\.\d+", sys.argv[1]):
        sys.exit("usage: update_packages.py vX.Y.Z-fork.N")
    tag = sys.argv[1]
    version = tag[1:]

    src_url = "%s/archive/refs/tags/%s.tar.gz" % (REPO, tag)
    src_sha = hashlib.sha256(fetch(src_url)).hexdigest()
    with open(FORMULA, encoding="utf-8") as f:
        rb = f.read()
    rb = sub1(r'^  url "[^"]*"$', '  url "%s"' % src_url, rb)
    rb = sub1(r'^  version "[^"]*"$', '  version "%s"' % version, rb)
    rb = sub1(r'^  sha256 "[0-9a-f]{64}"$', '  sha256 "%s"' % src_sha, rb)
    with open(FORMULA, "w", encoding="utf-8") as f:
        f.write(rb)
    print("formula   %s  %s" % (src_sha, src_url))

    with open(MANIFEST, encoding="utf-8") as f:
        m = json.load(f)
    m["version"] = version
    for arch, plat in ARCHES.items():
        name = "ugrep-%s-%s" % (version, plat)
        url = "%s/releases/download/%s/%s.zip" % (REPO, tag, name)
        published = fetch(url + ".sha256").decode().split()[0]
        actual = hashlib.sha256(fetch(url)).hexdigest()
        if published != actual:
            sys.exit("update_packages.py: %s.sha256 says %s, the zip is %s" % (url, published, actual))
        m["architecture"][arch].update(url=url, hash=actual, extract_dir=name)
        print("manifest  %s  %s" % (actual, url))
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(m, f, indent=4, ensure_ascii=False)
        f.write("\n")


if __name__ == "__main__":
    main()
