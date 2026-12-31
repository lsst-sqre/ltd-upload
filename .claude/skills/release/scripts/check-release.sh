#!/usr/bin/env bash
# Check that a commit is ready to be released as vX.Y.Z.
#
# Usage: check-release.sh X.Y.Z [ref]
#
# `ref` is the commit to check and defaults to origin/main, the commit that
# gets tagged. Pass HEAD on the branch that collects the changelog. The
# changelog checks are the ones the `verify` job of
# .github/workflows/release.yaml runs after the tag is pushed, when it is too
# late to fix anything: keep the two in step. It also checks that the tag is
# new, that the notes name each action and each locked package whose version
# changed, with its new version next to the name, and CI.
#
# Prints the release notes and exits 0 if every check passes. Otherwise it
# prints each failure as a ::FAIL:: line and exits 1.
set -uo pipefail

version="${1:-}"
ref="${2:-origin/main}"
if ! printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "usage: check-release.sh X.Y.Z [ref]" >&2
  exit 2
fi
tag="v$version"

cd "$(git rev-parse --show-toplevel)" || exit 2
# Origin's tags are read into a namespace of their own. The clone's own tags
# are not used: a local tag can be stale or hand-made, and `git fetch --tags`
# fails once the floating major tag has moved on origin.
if ! git fetch --quiet origin ||
  ! git fetch --quiet --prune origin '+refs/tags/v*:refs/origin-tags/v*'; then
  echo "::FAIL:: git fetch origin failed." >&2
  exit 1
fi
commit="$(git rev-parse --verify --quiet "${ref}^{commit}")" || {
  echo "::FAIL:: '$ref' is not a commit." >&2
  exit 1
}
main="$(git rev-parse --verify --quiet 'origin/main^{commit}')"

failures=0
fail() {
  echo "::FAIL:: $*" >&2
  failures=$((failures + 1))
}

echo "=== $tag at $ref ($commit) ==="

# The tag is new, and is the highest version. A version tag cannot be moved
# or deleted, so neither can be put right afterwards.
tags="$(git for-each-ref --format='%(refname:strip=2)' refs/origin-tags/ |
  grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -u)"
if printf '%s\n' "$tags" | grep -Fxq "$tag"; then
  fail "$tag already exists on origin."
fi
latest="$(printf '%s\n' "$tags" | sed 's/^v//' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
if [ -n "$latest" ]; then
  highest="$(printf '%s\n%s\n' "$latest" "$version" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
  if [ "$highest" != "$version" ] || [ "$latest" = "$version" ]; then
    fail "$version is not higher than the latest release, $latest."
  else
    echo "latest release: $latest"
  fi
fi

if [ -z "$main" ]; then
  fail "origin/main could not be read."
fi

# No fragments are left to collect.
fragments="$(git ls-tree --name-only "$commit" changelog.d/ |
  grep -Ev '^changelog\.d/(_.*|scriv\.ini)$' || true)"
if [ -n "$fragments" ]; then
  fail "Uncollected changelog fragments remain: $(printf '%s' "$fragments" | tr '\n' ' ')"
fi

# CHANGELOG.md starts with this version, dated today.
changelog="$(git show "$commit:CHANGELOG.md" 2> /dev/null)" || {
  fail "$ref has no CHANGELOG.md."
  changelog=''
}
heading="$(printf '%s\n' "$changelog" | grep -m1 '^## ')"
today="$(date +%F)"
if ! printf '%s\n' "$changelog" | grep -Eq "^## ${version//./\\.}( |\$)"; then
  fail "CHANGELOG.md has no '## $version' section."
elif [ "$heading" != "## $version ($today)" ]; then
  fail "The first section of CHANGELOG.md is '$heading', expected '## $version ($today)'. The date is the day the tag is pushed."
fi

# The section is not empty. This is the extraction release.yaml does.
notes="$(printf '%s\n' "$changelog" | awk -v ver="$version" '
  BEGIN { gsub(/[.]/, "[.]", ver); heading = "^## " ver "( |$)" }
  $0 ~ heading { found = 1; flag = 1; next }
  flag && (/^## / || /^<a id=.changelog-/) { exit }
  flag && /^[ \t\r]*$/ { blank++; next }
  flag {
    if (started) for (; blank > 0; blank--) print ""
    blank = 0; started = 1
    print
  }
')"
if ! printf '%s' "$notes" | grep -q '[^[:space:]]'; then
  fail "The '## $version' section of CHANGELOG.md is empty."
fi

# An extended regular expression that matches $1 as a whole version, not as
# part of a longer one (1.2.3 does not match in 11.2.3 or in 1.2.30).
version_re() {
  printf '(^|[^0-9.])v?%s([^0-9.]|\\.?$|\\.[^0-9])' \
    "$(printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g')"
}

# The text that belongs to each mention of `$1` in the notes. A line is cut
# at its names in backticks. The text between two names belongs to the name
# before it, except for a closing "version X of [the]", which belongs to the
# name after it. The text before the first name of a line and after its last
# name belongs to that name. One line can name several packages, and two of
# them can be at the same version (boto3 and botocore always are), so a
# version that belongs to a neighbour says nothing about this name. A version
# that is itself in backticks is text, not a name.
own_text() {
  printf '%s\n' "$notes" | awk -v name="$1" '
    # Cut the text between two names: `head` is for the name before it,
    # `tail` for the name after it.
    function cut(seg) {
      if (match(seg, /(version[[:space:]]+)?v?[0-9][0-9A-Za-z.+!_-]*[[:space:]]+of[[:space:]]+(the[[:space:]]+)?$/)) {
        head = substr(seg, 1, RSTART - 1)
        tail = substr(seg, RSTART)
      } else {
        head = seg
        tail = ""
      }
    }
    {
      # raw[2], raw[4], ... are the spans in backticks. A span that is a
      # version is joined to the text on both sides of it.
      n = split($0, raw, "`")
      m = 1
      part[1] = raw[1]
      for (i = 2; i <= n; i += 2) {
        if (i < n && raw[i] != name && raw[i] ~ /^v?[0-9][0-9A-Za-z.+!_-]*$/) {
          part[m] = part[m] " " raw[i] " " raw[i + 1]
        } else {
          part[++m] = raw[i]
          part[++m] = (i < n ? raw[i + 1] : "")
        }
      }
      n = m
      for (i = 2; i <= n; i += 2) {
        if (part[i] != name) continue
        if (i == 2) {
          before = part[1]
        } else {
          cut(part[i - 1])
          before = tail
        }
        if (i + 1 > n) {
          after = ""
        } else if (i + 2 > n) {
          after = part[i + 1]
        } else {
          cut(part[i + 1])
          after = head
        }
        print before " " after
      }
    }'
}

# Reads "name before after" lines, as unreleased.sh prints them, and fails
# for each name that the notes do not give in backticks with its new version
# in the text that belongs to it. $1 says what the names are, for the
# messages.
check_named() {
  local kind="$1" name before after text wanted
  while read -r name before after; do
    [ -n "$name" ] || continue
    text="$(own_text "$name")"
    if [ -z "$text" ]; then
      fail "The $kind \`$name\` changed ($before -> $after) but the '## $version' section does not mention it."
      continue
    fi
    # Something that is no longer used (-) has no new version to name. For
    # an action whose commit changed under the same version
    # (version@commit), the name is enough.
    case "$after" in
      - | *@*) continue ;;
    esac
    # Each version that is new is named. One that was already in the last
    # release need not be.
    for wanted in ${after//,/ }; do
      case ",$before," in *",$wanted,"*) continue ;; esac
      if ! printf '%s\n' "$text" | grep -Eq "$(version_re "$wanted")"; then
        fail "The '## $version' section mentions \`$name\` but does not give its new version, $wanted, next to it ($before -> $after). Write the name followed by its version, or 'version $wanted of' before the name."
      fi
    done
  done
}

# Each action that action.yaml runs and each package locked in
# requirements.txt whose version changed since the last release is in the
# notes, with its new version. Dependabot pull requests add no changelog
# fragment, so their updates reach the notes only if someone writes them in.
export RELEASE_SKILL_FETCHED=1
actions="$("$(dirname "$0")/unreleased.sh" --actions "$commit")" || {
  fail "unreleased.sh could not list the actions that changed."
  actions=''
}
check_named action <<EOF
$actions
EOF
packages="$("$(dirname "$0")/unreleased.sh" --packages "$commit")" || {
  fail "unreleased.sh could not list the locked packages that changed."
  packages=''
}
check_named "locked package" <<EOF
$packages
EOF

# CI on the commit to tag. Both workflows run on main, and every check that
# ran there must have passed. `Test the action` is the only run of the
# action's install and command line; it does not upload.
tab="$(printf '\t')"
if [ -n "$main" ] && [ "$commit" = "$main" ]; then
  repo="$(git remote get-url origin | sed -E 's|^.*github\.com[:/]||; s|\.git$||')"
  if runs="$(gh api "repos/$repo/commits/$commit/check-runs" \
    --jq '.check_runs[] | "\(.name)\t\(.status)\t\(.conclusion)"' 2> /dev/null)"; then
    for check in 'Lint with pre-commit' 'Test the action'; do
      if ! printf '%s\n' "$runs" | grep -q "^${check}${tab}"; then
        fail "CI check '$check' has not run on origin/main."
      fi
    done
    while IFS="$tab" read -r check status conclusion; do
      [ -n "$check" ] || continue
      case "$status $conclusion" in
        'completed success' | 'completed skipped' | 'completed neutral')
          echo "CI: $check $conclusion"
          ;;
        completed\ *)
          fail "CI check '$check' on origin/main concluded '$conclusion'."
          ;;
        *)
          fail "CI check '$check' on origin/main is still '$status'. Wait for it."
          ;;
      esac
    done <<EOF
$runs
EOF
  else
    fail "Could not read the checks of origin/main with gh."
  fi
else
  echo "CI: $ref is not origin/main; read the pull request's checks instead."
fi

echo "=== release notes ==="
printf '%s\n' "$notes"
echo "====================="
if [ "$failures" -gt 0 ]; then
  echo "$failures check(s) failed. Do not tag." >&2
  exit 1
fi
echo "ALL GREEN — $ref is ready for $tag."
