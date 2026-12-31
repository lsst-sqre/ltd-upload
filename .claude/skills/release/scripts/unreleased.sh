#!/usr/bin/env bash
# Show what has changed since the last release.
#
# Usage: unreleased.sh [ref]              a summary for a person
#        unreleased.sh --actions [ref]    only "name old new" lines
#        unreleased.sh --packages [ref]   only "name old new" lines
#
# `ref` defaults to origin/main. The last release is the highest vX.Y.Z tag
# on origin.
#
# The summary lists the changelog fragments, the shipped files (`action.yaml`
# and `requirements.txt`) that differ from the release, each action that
# `action.yaml` runs whose version changed, and each package locked in
# `requirements.txt` whose version changed. Dependabot pull requests add no
# changelog fragment, so those two lists are how an update gets into the
# release notes: the action and the locked packages are code that runs in
# every workflow that uses this action, in the step that holds the LTD
# password.
set -euo pipefail

mode=summary
case "${1:-}" in
  --actions)
    mode=actions
    shift
    ;;
  --packages)
    mode=packages
    shift
    ;;
esac
ref="${1:-origin/main}"

cd "$(git rev-parse --show-toplevel)"
# Origin's tags are read into a namespace of their own. The clone's own tags
# are not used: a local tag can be stale or hand-made, and `git fetch --tags`
# fails once the floating major tag has moved on origin. check-release.sh
# has already fetched when it calls this script.
if [ -z "${RELEASE_SKILL_FETCHED:-}" ]; then
  git fetch --quiet origin
  git fetch --quiet --prune origin '+refs/tags/v*:refs/origin-tags/v*'
fi
commit="$(git rev-parse --verify --quiet "${ref}^{commit}")" || {
  echo "::FAIL:: '$ref' is not a commit." >&2
  exit 1
}
last="$(git for-each-ref --format='%(refname:strip=2)' refs/origin-tags/ |
  grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed 's/^v//' |
  sort -t. -k1,1n -k2,2n -k3,3n | tail -1)"
if [ -z "$last" ]; then
  echo "::FAIL:: origin has no vX.Y.Z tag to compare with." >&2
  exit 1
fi
last_ref="refs/origin-tags/v$last"
last="v$last"

# Print a file as it is at a commit, or nothing if the commit does not have
# it. Releases up to v1.2.3 have no requirements.txt: they resolved their
# packages when the action ran.
file_at() {
  if git cat-file -e "$1:$2" 2> /dev/null; then
    git show "$1:$2"
  fi
}

# "name version sha" for each action that action.yaml runs at a commit. The
# version is the one in the trailing comment of a pin
# (`uses: owner/repo@<sha> # v1.2.3`), or the ref itself for an action
# referenced by tag (`uses: owner/repo@v4`). `sha` is `-` unless the action
# is pinned by commit.
pins() {
  file_at "$1" action.yaml | awk '
    /^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]/ {
      line = $0
      sub(/^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]*/, "", line)
      comment = ""
      at = match(line, /[[:space:]]+#/)
      if (at) {
        comment = substr(line, at)
        line = substr(line, 1, at - 1)
        sub(/^[[:space:]]+#[[:space:]]*/, "", comment)
        sub(/[[:space:]].*$/, "", comment)
      }
      gsub(/["\047]/, "", line)
      gsub(/[[:space:]]+$/, "", line)
      if (line ~ /^\.\// || line ~ /^docker:/) next
      at = index(line, "@")
      if (!at) next
      name = substr(line, 1, at - 1)
      target = substr(line, at + 1)
      sha = (length(target) == 40 && target ~ /^[0-9a-f]+$/) ? target : "-"
      version = (comment != "") ? comment : target
      sub(/^v/, "", version)
      if (version == sha) version = substr(sha, 1, 12)
      print name, version, sha
    }' | sort -u
}

# "name version -" for each package locked in requirements.txt at a commit.
# A requirement line is `name==version`, which an environment marker
# (`; ...`) and a line continuation may follow; the hash lines are indented.
# Names are printed in their normalized form: lower case, with each run of
# `-`, `_` and `.` as one `-`.
locked() {
  file_at "$1" requirements.txt | awk '
    /^[A-Za-z0-9][A-Za-z0-9._-]*(\[[^]]*\])?[[:space:]]*==/ {
      line = $0
      sub(/[[:space:]]*\\$/, "", line)
      sub(/[[:space:]]*;.*$/, "", line)
      at = index(line, "==")
      name = tolower(substr(line, 1, at - 1))
      version = substr(line, at + 2)
      sub(/\[.*$/, "", name)
      gsub(/[[:space:]]/, "", name)
      gsub(/[-_.]+/, "-", name)
      gsub(/[[:space:]]/, "", version)
      print name, version, "-"
    }' | sort -u
}

# Join the lists that `$1` prints for the last release and for the commit, by
# name. Something can be used at more than one version, so versions are
# compared as sets. An action whose version is the same but whose pinned
# commit changed is reported with the new commit.
compare() {
  {
    "$1" "$last_ref" | sed 's/^/old /'
    "$1" "$commit" | sed 's/^/new /'
  } | awk '
    function add(list, item) { return list (list ? "," : "") item }
    $1 == "old" { oldv[$2] = add(oldv[$2], $3); if ($4 != "-") olds[$2] = add(olds[$2], $4) }
    $1 == "new" { newv[$2] = add(newv[$2], $3); if ($4 != "-") news[$2] = add(news[$2], $4) }
    END {
      for (name in oldv) names[name] = 1
      for (name in newv) names[name] = 1
      for (name in names) {
        before = (name in oldv) ? oldv[name] : "-"
        after = (name in newv) ? newv[name] : "-"
        if (before != after) {
          print name, before, after
        } else if (olds[name] != "" && news[name] != "" && olds[name] != news[name]) {
          print name, before, after "@" substr(news[name], 1, 12)
        }
      }
    }' | sort
}

actions="$(compare pins)"
packages="$(compare locked)"

if [ "$mode" = actions ]; then
  [ -z "$actions" ] || printf '%s\n' "$actions"
  exit 0
fi
if [ "$mode" = packages ]; then
  [ -z "$packages" ] || printf '%s\n' "$packages"
  exit 0
fi

fragments="$(git ls-tree --name-only "$commit" changelog.d/ |
  grep -Ev '^changelog\.d/(_.*|scriv\.ini)$' || true)"
shipped="$(git diff --name-only "$last_ref" "$commit" -- action.yaml requirements.txt)"

echo "=== $ref ($commit) since $last ==="
echo "Changelog fragments:"
if [ -n "$fragments" ]; then printf '%s\n' "$fragments" | sed 's/^/  /'; else echo "  none"; fi
echo "Shipped files that differ from $last:"
if [ -n "$shipped" ]; then printf '%s\n' "$shipped" | sed 's/^/  /'; else echo "  none"; fi
echo "Actions that changed (- means not used):"
if [ -n "$actions" ]; then
  printf '%s\n' "$actions" | awk '{printf "  %s: %s -> %s\n", $1, $2, $3}'
else
  echo "  none"
fi
echo "Locked packages that changed (- means not locked):"
if [ -n "$packages" ]; then
  printf '%s\n' "$packages" | awk '{printf "  %s: %s -> %s\n", $1, $2, $3}'
else
  echo "  none"
fi
if [ -z "$fragments" ] && [ -z "$shipped" ]; then
  echo "Nothing to release: no fragments, and the shipped files are the ones in $last."
fi
