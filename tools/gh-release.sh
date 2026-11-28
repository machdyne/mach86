#!/bin/sh
# Publish output/release as the GitHub release TAG (docs/releases.md).
#
#   tools/gh-release.sh v0.1            publish
#   tools/gh-release.sh v0.1 --draft    a draft, to look at first
#
# Needs the GitHub CLI, logged in (gh auth login). The tag is made here
# (on the commit checked out) and pushed, if it isn't already.
set -eu
cd "$(dirname "$0")/.."
OUT=output/release
TAG=${1:-}
[ -n "$TAG" ] || { echo "usage: tools/gh-release.sh TAG [--draft]"; exit 1; }
DRAFT=""
[ "${2:-}" = "--draft" ] && DRAFT="--draft"

[ -f "$OUT/SHA256SUMS" ] || { echo "gh-release: nothing in $OUT: run make release TAG=$TAG first"; exit 1; }
python3 -c "import json,sys; sys.exit(0 if json.load(open('$OUT/MANIFEST.json'))['version'] == '$TAG' else 1)" || {
    echo "gh-release: $OUT was built for another tag: rm -rf $OUT; make release TAG=$TAG"; exit 1; }
(cd "$OUT" && sha256sum --quiet -c SHA256SUMS) || { echo "gh-release: a file differs from SHA256SUMS"; exit 1; }
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
    echo "gh-release: there are uncommitted changes: commit them first, then make release again"
    exit 1
fi
command -v gh >/dev/null 2>&1 || { echo "gh-release: the GitHub CLI (gh) is missing"; exit 1; }

if ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    git tag -a "$TAG" -m "Mach86 $TAG"
fi
git push origin "refs/tags/$TAG"

files=$(cd "$OUT" && ls mach86-*.bit mach86-card.zip source-*.tar.gz THIRD-PARTY.txt MANIFEST.json SHA256SUMS)
(cd "$OUT" && gh release create "$TAG" $DRAFT --verify-tag --title "Mach86 $TAG" --notes-file NOTES.md $files)
echo "gh-release: published $TAG${DRAFT:+ (draft)}"
