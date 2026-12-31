#!/usr/bin/env bash
# Point the README's examples at a published release.
#
# Usage: pin-readme.sh vX.Y.Z
#
# Rewrites every `lsst-sqre/ltd-upload@<sha> # vA.B.C` pin in README.md to the
# commit that the vX.Y.Z tag points to on origin, and the version in the
# `gh api .../commits/vA.B.C` example. Run it on a branch from origin/main
# after the release exists, then commit README.md.
set -euo pipefail

tag="${1:-}"
if ! printf '%s\n' "$tag" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "usage: pin-readme.sh vX.Y.Z" >&2
  exit 2
fi

cd "$(git rev-parse --show-toplevel)"

# Ask origin, not the local clone: a local tag can be stale or hand-made.
# The peeled line (`^{}`) is the commit of an annotated tag.
refs="$(git ls-remote --tags origin "refs/tags/$tag" "refs/tags/$tag^{}")"
sha="$(printf '%s\n' "$refs" | awk '$2 ~ /\^\{\}$/ {print $1}')"
if [ -z "$sha" ]; then
  sha="$(printf '%s\n' "$refs" | awk 'NR == 1 {print $1}')"
fi
if ! printf '%s\n' "$sha" | grep -Eq '^[0-9a-f]{40}$'; then
  echo "::FAIL:: $tag does not exist on origin." >&2
  exit 1
fi

SHA="$sha" TAG="$tag" perl -pi -e '
  s{(lsst-sqre/ltd-upload\@)[0-9a-f]{40}( # )v\d+\.\d+\.\d+}{$1$ENV{SHA}$2$ENV{TAG}}g;
  s{(ltd-upload/commits/)v\d+\.\d+\.\d+}{$1$ENV{TAG}}g;
' README.md

pins="$(grep -c "lsst-sqre/ltd-upload@$sha # $tag" README.md || true)"
others="$(grep -En 'lsst-sqre/ltd-upload@[0-9a-f]{40}' README.md | grep -v "@$sha # $tag" || true)"
if [ "$pins" -eq 0 ]; then
  echo "::FAIL:: README.md has no 'lsst-sqre/ltd-upload@<sha> # vX.Y.Z' pin to update." >&2
  exit 1
fi
if [ -n "$others" ]; then
  echo "::FAIL:: These pins were not updated; fix them by hand:" >&2
  echo "$others" >&2
  exit 1
fi

echo "$pins pin(s) in README.md now reference $sha # $tag"
# A new major version also changes the floating tag the prose names, as
# `lsst-sqre/ltd-upload@vN` and as `vN` on its own.
major="${tag%%.*}"
# shellcheck disable=SC2016
stale="$(grep -En 'ltd-upload@v[0-9]+|`v[0-9]+`' README.md |
  grep -Ev "ltd-upload@${major}([^0-9.]|\$)|\`${major}\`" || true)"
if [ -n "$stale" ]; then
  echo "Check these mentions of another major tag by hand:"
  echo "$stale"
fi
git --no-pager diff --stat -- README.md
