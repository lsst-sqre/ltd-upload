# ltd-upload

A GitHub Action for uploading a website to Rubin Observatory's [LSST the Docs](https://sqr-006.lsst.io) documentation hosting platform.

**This actions requires you to set up Python,** either directly with [actions/setup-python](https://github.com/actions/setup-python) or indirectly through an action like [lsst-sqre/run-tox](https://github.com/lsst-sqre/run-tox).

## Example usage

```yaml
name: Python CI

"on":
  push:
    tags:
      - "*"
    branches:
      - "main"
  pull_request: {}

jobs:

  docs:
    runs-on: ubuntu-latest

    steps:
      - uses: actions/checkout@v3
        with:
          fetch-depth: 0 # full history for setuptools_scm

      - name: Build documentation
        uses: lsst-sqre/run-tox@v1
        with:
          python-version: "3.10"
          tox-envs: "docs"

      - name: Upload documentation
        uses: lsst-sqre/ltd-upload@2c4313f6af632f227d98161d27df9541464ddca7 # v1.2.4
        with:
          project: "example"
          dir: "docs/_build/html"
          username: ${{ secrets.ltd_username }}
          password: ${{ secrets.ltd_password }}
```

The example pins the action to the commit of a release rather than to a tag (see [Pinning the action](#pinning-the-action)).

## Pinning the action

Reference the action by the full commit SHA of a release, with the version in a trailing comment:

```yaml
- uses: lsst-sqre/ltd-upload@2c4313f6af632f227d98161d27df9541464ddca7 # v1.2.4
```

The step receives the LTD service account's password, so it should run exactly the code that was reviewed for that release. A commit SHA names one immutable commit. The floating major tag (`v1`) moves with every release, and `lsst-sqre/ltd-upload@v1` picks up each new release without a change in your repository.

The SHA of each release is the commit its `vX.Y.Z` tag points to, shown on the [releases page](https://github.com/lsst-sqre/ltd-upload/releases) and by:

```sh
gh api repos/lsst-sqre/ltd-upload/commits/v1.2.4 --jq .sha
```

Let Dependabot keep the pin current. With the version comment in place it updates the SHA and the comment together:

```yaml
# .github/dependabot.yml
version: 2
updates:
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "monthly"
```

## Inputs

- `project` (string, required) the name of the LTD project (e.g. "developer" for "developer.lsst.io").
- `dir` (string, required) the root directory path of the website build.
- `username` (string, required) the username for the LTD service account.
- `password` (string, required) the password for the LTD service account.

`project` and `dir` are each passed to `ltd upload` as one literal argument. The shell does not expand them, so a `~`, a `$VARIABLE` or a space in the value is taken as written. Use an expression such as `${{ github.workspace }}` to build a path.

## Outputs

No outputs.

## Developer guide

This repository provides a **composite** GitHub Action, a type of action that packages multiple regular actions into a single step.
We do this to make the GitHub Actions workflows of all our software projects more consistent and easier to maintain.
[You can learn more about composite actions in the GitHub documentation.](https://docs.github.com/en/actions/creating-actions/creating-a-composite-action)

### Dependencies

The action installs [LTD Conveyor](https://ltd-conveyor.lsst.io) and its dependencies from `requirements.txt`, which pins every package by version and hash. pip installs it with `--require-hashes` from wheels only, into a virtual environment of its own, so a run of the action resolves nothing.

`requirements.in` names the direct dependency (`ltd-conveyor`, at an exact version). To refresh the locked dependencies, run this with [uv](https://docs.astral.sh/uv/) installed and commit both files:

```sh
make update-deps
```

The lock leaves out releases published in the last seven days.

### Testing

The `Test` workflow runs the action from the checkout with `LTD_SKIP_UPLOAD=true`, which makes `ltd upload` return before it contacts the LTD service. This covers the locked install and the command line, and needs no credentials. It does not cover an upload.

### Changelog

A pull request that changes what a user of the action gets adds a changelog fragment, `changelog.d/<date>_<topic>.md`, that says what a workflow using the action will notice (`uvx scriv create` scaffolds one from the template). The fragments are collected into [CHANGELOG.md](CHANGELOG.md) with [scriv](https://scriv.readthedocs.io) when a release is prepared, and the version's section becomes the notes of the GitHub release. The scriv configuration is `changelog.d/scriv.ini`.

Dependabot pull requests add no fragment. The action that `action.yaml` runs and the packages locked in `requirements.txt` are code that runs in every workflow that uses this action, in the step that holds the LTD password, so their updates are written into the changelog when the release is prepared. `.claude/skills/release/scripts/unreleased.sh` lists each action and each locked package whose version changed since the last release.

### Releasing

Releases are tagged with a [semantic version](https://semver.org) with a `v` prefix, of the form `vX.Y.Z` exactly. Choose the version based on compatibility for users of this action. If backwards compatibility is broken, bump the major version.

A release reaches every workflow that references the floating `v1` tag as soon as that tag moves, and the `Test` workflow does not cover an upload. Before releasing a change to `action.yaml` or `requirements.txt`, run one upload from a repository that uses the action, with the action referenced by the commit SHA to be released.

1. On a branch, write a fragment for each action or locked package update that has none, then run:

   ```sh
   uvx scriv collect --version X.Y.Z
   ```

   This moves the fragments into a new `## X.Y.Z (date)` section at the top of `CHANGELOG.md` and deletes them. Review and edit the section, which becomes the release notes word for word, then open a pull request and merge it. The date in the heading is the day the tag is pushed.
2. Tag `vX.Y.Z` on `main` and push the tag with `git`, naming the commit so that it does not depend on what is checked out:

   ```sh
   git fetch origin && git tag vX.Y.Z origin/main && git push origin vX.Y.Z
   ```

   The tag must have exactly that form and point to a commit on `main`, and only a repository administrator can create it. A version tag cannot be moved or deleted afterwards, so a tag on the wrong commit uses up that version. Do not create the tag by publishing a release from the Releases page: that release is public before the checks and the approval have happened.
3. The tag starts the [Release](.github/workflows/release.yaml) workflow, which runs two jobs:
   - `verify` checks that the tag has the form `vX.Y.Z`, points to a commit on `main` and would move the major version tag forward, that no fragments remain in `changelog.d/`, and that `CHANGELOG.md` has a non-empty `## X.Y.Z` section. Its summary shows the release notes. It then runs the action from the tagged commit as the `Test` workflow does.
   - `release` waits for approval in the `release` environment and repeats the tag and changelog checks. It then moves the major version tag (`v1`) to the release, or creates it for a new major version, and creates the GitHub release with the changelog section as its notes. It moves the major version tag forward only: it stops if the tag points to a commit that is not an ancestor of the release, so approving an older release late, or re-running an old run, cannot take `v1` back. If a GitHub release already exists for the tag, the job leaves it as it is and still moves the major version tag.
4. Approve the `release` job from the workflow run page (**Review deployments**).
5. On a second pull request, update the pinned SHA in this README's examples to the new release (`.claude/skills/release/scripts/pin-readme.sh vX.Y.Z`).

The `release` skill in `.claude/skills/release/` takes Claude Code through these steps, and its `check-release.sh X.Y.Z` script runs the changelog checks of the `verify` job before the tag is pushed.

Release tags are permanent: a tag ruleset blocks moving or deleting `vX.Y.Z` tags, and releases are immutable. If a release is wrong, fix it in a new version.

#### Release configuration

The `release` job checks nothing out and runs no code from the repository or its dependencies: it reads the tags, `main` and `CHANGELOG.md` from git as data. The action itself runs only in `verify`, which has a read-only token and no secrets. The `release` job creates the GitHub release with its own `GITHUB_TOKEN` (`contents: write`). The other pieces it depends on are repository settings:

| Setting | Purpose |
| ------- | ------- |
| `release` environment | Required reviewer, no administrator bypass, deployments limited to `v*.*.*` tags. |
| Release GitHub App (`ltd-upload-release`) | Owned by the organization and installed on this repository only, with the single permission "Contents: Read and write". It is used only to push the floating `vX` tag. |
| `RELEASE_APP_CLIENT_ID` variable and `RELEASE_APP_PRIVATE_KEY` secret of the `release` environment | The App's client ID and private key. The key is readable only by a job running in the environment, so only after approval. The job exchanges it for a one-hour token limited to this repository. |
| Tag ruleset for `vX.Y.Z` | Blocks updating and deleting version tags. |
| Tag ruleset for creating `vX.Y.Z` | Restricts creating version tags to repository administrators. A tag starts the release workflow and is what Dependabot offers to users of the action, so no other credential with write access (the release App, a workflow's `GITHUB_TOKEN`) may add one. It is a separate ruleset so that its bypass does not extend to updating or deleting. |
| Tag ruleset for all other tags | Restricts creating any tag outside `v*` to repository administrators. Dependabot reads a bare version tag such as `1.9.9` as a release in the same series as `v1.0.0` and offers its commit to users that pin the action by SHA, so the credentials that cannot create a `v` tag must not be able to create one of these either. |
| Tag ruleset for the floating major tags | Restricts creating, updating and deleting `vX` tags to its bypass list, which should hold the release App only so that the `release` job is the one way to move them. The `GITHUB_TOKEN` is not on it. |

To set up the release App (an organization owner does this once):

1. Register a GitHub App owned by `lsst-sqre` named `ltd-upload-release`. Set the homepage URL to this repository, turn the webhook off, grant the repository permission "Contents: Read and write" and nothing else, and choose "Only on this account".
2. Install the App on `lsst-sqre` with only this repository selected.
3. Generate a private key for the App, then store the App's client ID and the key in the `release` environment:

   ```sh
   gh variable set RELEASE_APP_CLIENT_ID --repo lsst-sqre/ltd-upload --env release --body '<client ID>'
   gh secret set RELEASE_APP_PRIVATE_KEY --repo lsst-sqre/ltd-upload --env release < private-key.pem
   rm private-key.pem
   ```

4. Add the App to the bypass list of the "Major version tags" ruleset, and to no other ruleset.

To rotate the key, generate a new one in the App's settings, set the secret again and delete the old key there.
Do not use this App in another workflow or store its key anywhere else: whatever holds the key can move the major tag.
