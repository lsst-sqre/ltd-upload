---
name: release
description: Releases a new version of the lsst-sqre/ltd-upload action — checks that the commit has run a real upload, collects the changelog on a pull request for the user to review (or merges it itself when asked to auto-run the release), tags vX.Y.Z on main, waits for the user to approve the release environment, then updates the pinned SHAs in the README. Use when asked to release, cut or prepare a version, auto-run a release, collect the changelog, tag a release, or update the README pins after a release in this repo.
---

# Release

A release is two pull requests around one tag. "Releasing" in `README.md`
describes the workflow and the repository settings behind it; this is the
order to work in.

Workflows that reference the floating `v1` tag get a release as soon as `v1`
moves, in the step that holds their LTD password. The `Test` workflow runs
the action's install and command line and stops before the upload: step 1 is
the only test of an upload.

Work from a clone of `lsst-sqre/ltd-upload` with `gh` signed in as a
repository administrator (only an administrator can create a version tag).
Ask the user for the Jira ticket if they have not named one: branches are
`tickets/DM-XXXXX-…`, and pull request titles start with `DM-XXXXX:`.

The user reviews the release pull request. Open it, then wait: they may
change the wording of the changelog, merge it themselves, or tell you to
merge it. Merge it without waiting only when the user has asked to
**auto-run** the release, which is usual for a release that only updates
dependencies. Auto-run covers that merge and nothing else: every check still
has to pass.

Being asked to release covers pushing the tag once the release pull request
is merged, and opening and merging the README pull request after the
release, when the checks named in each step pass. If a check fails, stop and
tell the user: do not merge or tag around it. Never approve the `release`
environment yourself. That approval is the human check on the release.

## 1. See what is unreleased, and that it has uploaded

1. Run `.claude/skills/release/scripts/unreleased.sh`. It lists the
   changelog fragments, the shipped files (`action.yaml`,
   `requirements.txt`) that differ from the last release, each action in
   `action.yaml` whose version changed, and each package locked in
   `requirements.txt` whose version changed. With no fragments and no
   shipped file changed, there is nothing to release.
2. The commit to release is `origin/main`. If a shipped file changed, ask
   the user which repository has run an upload with the action at that
   commit, or which one to use. To run one, change the step in that
   repository's workflow, on a branch of that repository, to the commit:

   ```yaml
   uses: lsst-sqre/ltd-upload@<SHA of origin/main>
   ```

   Push the branch. The upload step must pass. Delete the branch afterwards.
   If the upload fails because the LTD service is unreachable and not
   because of the action, ask the user whether to wait or to release without
   it. Keep the SHA for step 4.

## 2. Collect the changelog on a pull request

1. Branch from `origin/main` as `tickets/DM-XXXXX-release-X.Y.Z`. Dependabot
   pull requests add no fragment, and a refresh of `requirements.txt` may
   not have one, so write one now for what the fragments do not cover
   (`changelog.d/<date>_dependencies.md`, under `### Other changes`): "The
   action runs version 7.1.0 of `actions/setup-python`, up from 7.0.0." and
   "The action installs version 1.46.2 of `boto3`, up from 1.45.5." Name
   each action or package in backticks and give its version now next to the
   name, with its version in the last release, and say what a user of the
   action will notice, security fixes included. Several packages can share
   one entry as a list in which each name is followed by its version
   ("`boto3` 1.46.2, `botocore` 1.46.2"). `check-release.sh` reads a version
   as belonging to one name: the name it follows, or the name that a
   "version X of" leads up to. One version for two names ("version 1.46.2 of
   `boto3` and `botocore`") does not pass. Do the same for a shipped file
   that changed with no fragment to explain it.
2. Choose the version from the fragments: a "New features" entry is a minor
   version, anything else a patch. A "Backwards-incompatible changes" entry
   is a new major version, which no workflow on `v1` receives. Check with
   the user before releasing one.
3. Run `uvx scriv collect --version X.Y.Z`, then edit the new section of
   `CHANGELOG.md`. scriv only concatenates the fragments: join the lists it
   leaves under one heading (it separates them with a blank line), and
   rewrite entries that describe the same thing twice, such as two updates
   of one package. The section becomes the release notes, word for word.
4. Commit as `Collect changelog for X.Y.Z`.
5. Run `.claude/skills/release/scripts/check-release.sh X.Y.Z HEAD` and fix
   what it reports. It reads the commit, not the working tree, so commit
   each fix before running it again.
6. Open a pull request titled `DM-XXXXX: Prepare the X.Y.Z release`.

## 3. Wait for the user's review, then merge

Unless the user asked to auto-run the release, stop here. Give the user the
pull request's link and the release notes that `check-release.sh` printed,
and say that the heading carries today's date, which has to be the day the
tag is pushed. Then wait for one of:

- The user merges it. Go on to step 4.
- The user tells you to merge it. Merge it as below.
- The user changes the wording on the branch, or asks you to. After every
  change, run `check-release.sh X.Y.Z HEAD` again and tell them the result.

If the user asked to auto-run the release, merge it as below without
waiting.

To merge, first bring the branch up to date:

- If the day has changed since the changelog was collected, change the date
  in the heading to today's.
- If `main` has moved since the branch was cut, rebase the branch (do not
  use "Update branch") and run `unreleased.sh HEAD` again: whatever landed
  is now part of the release and belongs in its notes. A change to the notes
  goes back to the user unless the release is auto-run. If a shipped file
  changed, go back to step 1 for the new commit.

Then run `check-release.sh X.Y.Z HEAD` once more and merge when
`Lint with pre-commit` and `Test the action` both pass:
`gh pr merge <n> --merge --delete-branch` (merge commits only).

## 4. Tag, and ask for the approval

1. Run `.claude/skills/release/scripts/check-release.sh X.Y.Z`. It checks
   `origin/main`: the changelog, the date, that the tag is new, and CI. The
   date in the heading is the day the tag is pushed. If the merge happened
   on an earlier day, fix the date with another pull request first, under
   the same rule as step 3. Then confirm that the shipped files are the ones
   that uploaded in step 1:

   ```sh
   git diff --stat <SHA from step 1> origin/main -- action.yaml requirements.txt
   ```

   The output must be empty.
2. Tag the commit by name, never whatever is checked out:

   ```sh
   git fetch origin && git tag vX.Y.Z origin/main && git push origin vX.Y.Z
   ```

   A version tag cannot be moved or deleted. A tag on the wrong commit uses
   up that version.
3. Find the `Release` run
   (`gh run list --workflow release.yaml --limit 1`), wait for its `verify`
   job to pass, and give the user the run's URL with the request to approve
   the `release` environment (**Review deployments**). The summary of
   `verify` shows the release notes. If `verify` fails, nothing has been
   published and the major tag has not moved: fix the cause on `main` and
   release the next patch version.
4. After the approval, wait for the run to finish, then confirm the result:

   ```sh
   git ls-remote --tags origin 'v*'    # vX and vX.Y.Z are the same commit
   gh release view vX.Y.Z --json url,isDraft
   ```

## 5. Update the README pins on a second pull request

The README's examples pin the action to the commit of the latest release,
which exists only now.

1. Branch from `origin/main` as `tickets/DM-XXXXX-readme-pin-X.Y.Z` and run
   `.claude/skills/release/scripts/pin-readme.sh vX.Y.Z`.
2. Read the diff: only the pinned SHAs, their version comments and the
   `gh api …/commits/vX.Y.Z` example change. For a new major version, also
   change the `vN` floating tag in the prose by hand.
3. Commit as `Pin the README examples to the X.Y.Z release` and open a pull
   request titled `DM-XXXXX: Pin the README examples to the X.Y.Z release`.
4. Merge it yourself when `Lint with pre-commit` and `Test the action` pass,
   with the same command as step 3, whether or not the release is auto-run.
   This pull request changes no code.
