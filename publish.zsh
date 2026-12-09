#!/usr/bin/env zsh
# =====================================================================
#  publish.zsh — publish this fork's binaries as release vX.Y.Z-fork.N
#  publish.zsh — 把本 fork 的執行檔發布為 release vX.Y.Z-fork.N
#
#    zsh publish.zsh --plan              print the release this HEAD would be
#    zsh publish.zsh [DIST]              say what would happen, change nothing
#    zsh publish.zsh [DIST] --publish    create the release, upload, read back
#
#  X.Y.Z is the latest upstream tag below HEAD, which is also what the binary
#  prints for --version. N counts this fork's releases of that upstream
#  version: a HEAD whose tree equals an existing vX.Y.Z-fork.N tag is already
#  published (nothing to do); any other HEAD gets N+1. Rebasing onto a new
#  upstream tag starts again at fork.1.
#  X.Y.Z 是 HEAD 底下最新的上游 tag，也是執行檔 --version 印出的版本。N 是本 fork 對該上游版本
#  的第幾次發布：HEAD 的 tree 與既有某個 vX.Y.Z-fork.N tag 相同，就是已發布（不做事）；其他
#  HEAD 得到 N+1。rebase 到新的上游 tag 之後從 fork.1 重新開始。
#
#  Why a fork tag and not upstream's: develop carries a source change (the
#  BRE anchor fix), so its binaries are not upstream vX.Y.Z's. The notes list
#  every file that differs from upstream, so nobody mistakes one for the other.
#  為什麼用 fork 自己的 tag 而不是上游的：develop 帶著原始碼修改（BRE 錨點修正），它的執行檔
#  不是上游 vX.Y.Z 的。release notes 列出每一個與上游不同的檔案，免得有人把兩者混為一談。
#
#  DIST (default dist/) holds the six archives fork-release.yml builds:
#  ugrep-X.Y.Z-fork.N-{linux,macos}-{x86_64,aarch64|arm64}.tar.zst and
#  ugrep-X.Y.Z-fork.N-windows-{x86_64,arm64}.zip, each with a .sha256.
#  DIST（預設 dist/）放著 fork-release.yml 建出的六份封存，各帶一個 .sha256。
#
#  REST only (gh api), so it also works where GraphQL is unreachable.
#  只用 REST（gh api），在碰不到 GraphQL 的地方也能用。
# =====================================================================

emulate -L zsh
setopt no_unset pipe_fail

HERE=${0:A:h}
cd -- "$HERE" || exit 1
REPO=${GITHUB_REPOSITORY:-raliclo/ugrep}
DIST=dist
MODE=dry
for a in "$@"; do
    case $a in
        --plan)    MODE=plan ;;
        --publish) MODE=publish ;;
        -h|--help) sed -n '3,33p' ${0:A} | sed 's/^# \{0,2\}//'; exit 0 ;;
        -*) print -u2 -- "publish.zsh: unknown option $a"; exit 2 ;;
        *) DIST=$a ;;
    esac
done
DIST=${DIST:A}
say() { print -r -- "$1" }
die() { print -r -u2 -- "publish.zsh: $1"; exit 1 }

sha256_of() {
    if command -v sha256sum >/dev/null; then sha256sum < $1
    else openssl dgst -sha256 -r < $1; fi | awk '{print $1}'
}

# 1. The upstream version, and this HEAD's fork tag.
# 1. 上游版本，以及這個 HEAD 的 fork tag。
git fetch -q --tags origin 2>/dev/null || true
UPSTREAM=$(git describe --tags --abbrev=0 --match 'v[0-9]*' --exclude '*-fork.*' HEAD) || die "no upstream v* tag below HEAD"
VERSION=${UPSTREAM#v}
[[ $VERSION == <->.<->.<-> ]] || die "latest upstream tag $UPSTREAM is not vX.Y.Z"
HEAD_SHA=$(git rev-parse HEAD)
HEAD_TREE=$(git rev-parse "HEAD^{tree}")
TAG='' PUBLISHED=false max=0
for t in ${(f)"$(git tag -l "$UPSTREAM-fork.*")"}; do
    n=${t##*-fork.}
    [[ $n == <-> ]] || continue
    (( n > max )) && max=$n
    if [[ $(git rev-parse "$t^{tree}") == $HEAD_TREE ]]; then TAG=$t; PUBLISHED=true; fi
done
[[ -n $TAG ]] || TAG=$UPSTREAM-fork.$(( max + 1 ))
NAME=${TAG#v}

if [[ $MODE == plan ]]; then
    # key=value lines, for $GITHUB_OUTPUT
    # key=value 格式，給 $GITHUB_OUTPUT
    print -r -- "upstream=$VERSION"
    print -r -- "tag=$TAG"
    print -r -- "name=$NAME"
    print -r -- "published=$PUBLISHED"
    exit 0
fi

say "ugrep $VERSION -> $REPO release $TAG"
say "  upstream: $UPSTREAM ($(git rev-parse --short "$UPSTREAM^{commit}"))"
say "  built   : ${HEAD_SHA[1,8]}"
if [[ $PUBLISHED == true ]]; then
    say "  this tree is already released as $TAG; nothing to do"
    exit 0
fi

# 2. Exactly the expected archives, each matching its .sha256.
# 2. 恰好是預期的封存，每一份都與它的 .sha256 相符。
PLATFORMS=(linux-x86_64 linux-aarch64 macos-x86_64 macos-arm64 windows-x86_64 windows-arm64)
typeset -a ASSETS
for plat in $PLATFORMS; do
    if [[ $plat == windows-* ]]; then f=$DIST/ugrep-$NAME-$plat.zip; else f=$DIST/ugrep-$NAME-$plat.tar.zst; fi
    [[ -f $f && -f $f.sha256 ]] || die "missing ${f:t} or its .sha256 in $DIST"
    want=$(awk '{print $1; exit}' $f.sha256)
    got=$(sha256_of $f)
    [[ $got == $want ]] || die "${f:t}: sha256 $got, its .sha256 says $want"
    ASSETS+=($f $f.sha256)
done
extra=$(cd -- $DIST && ls -1 | grep -v -x -F -f <(for a in $ASSETS; do print -r -- ${a:t}; done) || true)
[[ -z $extra ]] || die "$DIST holds files this release does not expect: ${extra//$'\n'/ }"

# A release or draft already using the tag name is refused, not replaced.
# 已有 release 或草稿用了這個 tag 名稱就拒絕，不取代。
taken=$(gh api --paginate "repos/$REPO/releases?per_page=100" --jq ".[] | select(.tag_name == \"$TAG\") | .id") || die "cannot list releases"
[[ -z $taken ]] || die "a release for $TAG already exists (id $taken), but its tag is not on this tree; delete it or push its tag first"

if [[ $MODE == dry ]]; then
    say "would create $TAG at ${HEAD_SHA[1,8]}, upload ${#ASSETS} assets, read each back, then make it public and latest"
    say "Nothing was changed."
    exit 0
fi

# What differs from upstream, for the notes: every file, by name.
# 與上游不同的地方，寫進 notes：逐一列出檔名。
diffs=$(git diff --stat=100 "$UPSTREAM" HEAD | sed 's/^/    /')
NOTES=$(cat <<EOF
ugrep $VERSION from this fork: upstream $UPSTREAM plus the \`develop\` commit ${HEAD_SHA[1,12]}. \`ugrep --version\` prints $VERSION; these are **not** upstream's binaries.

What differs from upstream $UPSTREAM:

$diffs

The source change: in a basic regex (\`-G\`, and ugrep run as \`grep\`) \`^\` and \`\$\` are anchors only where POSIX and GNU grep make them anchors (\`lib/convert.cpp\`, nine cases in \`tests/verify.sh\`). See \`fork/README.md\`.

| platform | build |
|---|---|
| linux-x86_64, linux-aarch64 | static (\`--enable-static\`), with PCRE2 (\`-P\`) and zlib, bzip2, xz, lz4, zstd |
| macos-x86_64, macos-arm64 | links only macOS's own libraries; no \`-P\`, compressed search limited to gzip and bzip2 |
| windows-x86_64, windows-arm64 | MSVC, static runtime; no \`-P\`, no compressed search |

Every binary passed a comparison against grep on a generated log (\`fork/smoke.sh\`); Linux and macOS also passed upstream's \`make test\`.
EOF
)

# 3. Draft (the tag is created at HEAD when it is published), upload, read
#    back, publish. A failure leaves a draft nobody sees and no tag.
# 3. 草稿（公開時才在 HEAD 建立 tag）、上傳、讀回、公開。中途失敗只留下一份沒人看得到的草稿，
#    也不會有 tag。
rel=$(gh api -X POST "repos/$REPO/releases" -f tag_name=$TAG -f target_commitish=$HEAD_SHA \
        -f name="ugrep $NAME" -f body="$NOTES" -F draft=true --jq .id) || die "could not create the draft"
say "  draft $rel"
for f in $ASSETS; do
    case $f in
        *.zip) ct=application/zip ;;
        *.zst) ct=application/zstd ;;
        *) ct=text/plain ;;
    esac
    gh api -X POST -H "Content-Type: $ct" \
        "https://uploads.github.com/repos/$REPO/releases/$rel/assets?name=${f:t}" \
        --input $f --jq .name >/dev/null || die "upload of ${f:t} failed; draft $rel left for inspection"
    say "  uploaded ${f:t}"
done

rb=$(mktemp -d)
trap 'rm -rf -- "$rb"' EXIT
gh api --paginate "repos/$REPO/releases/$rel/assets?per_page=100" --jq '.[] | "\(.id) \(.name)"' > $rb/list || die "cannot list the draft's assets"
for f in $ASSETS; do
    id=$(awk -v n=${f:t} '$2 == n {print $1}' $rb/list)
    [[ -n $id ]] || die "${f:t} is not on draft $rel"
    gh api -H 'Accept: application/octet-stream' "repos/$REPO/releases/assets/$id" > $rb/${f:t} || die "cannot read back ${f:t}"
    [[ $(sha256_of $rb/${f:t}) == $(sha256_of $f) ]] || die "${f:t} read back different bytes; draft $rel left for inspection"
done
say "  read back ${#ASSETS} assets, all identical"

gh api -X PATCH "repos/$REPO/releases/$rel" -F draft=false -f make_latest=true --jq .html_url || die "could not publish draft $rel"
# The tag must now exist and name HEAD.
# 此時 tag 必須存在，且指向 HEAD。
got=$(gh api "repos/$REPO/git/ref/tags/$TAG" --jq .object.sha) || die "release published but tag $TAG is missing"
[[ $got == $HEAD_SHA ]] || die "tag $TAG points at $got, not $HEAD_SHA"
