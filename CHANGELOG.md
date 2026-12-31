# Change log

Versions 1.0.0 through 1.2.3 are described on the [releases page](https://github.com/lsst-sqre/ltd-upload/releases).

<!-- scriv-insert-here -->

<a id='changelog-1.2.4'></a>
## 1.2.4 (2026-12-31)

### Bug fixes

- The `project` and `dir` inputs are each passed to `ltd upload` as one literal argument. The action used to expand both into its shell script, so the shell interpreted a `~`, a `$VARIABLE` or a space in the value. A value that relied on that must now be written out in full, for example with an expression such as `${{ github.workspace }}`. An empty `project` or `dir` fails the step with a message.

### Other changes

- The action installs version 0.8.4 of `ltd-conveyor` and its dependencies from `requirements.txt`, which locks every package by version and hash, into a virtual environment of its own. It used to resolve `ltd-conveyor<0.9`, its dependencies, pip and pipx from PyPI on every run. The action no longer upgrades pip or installs pipx in the job's Python environment.
- The other locked packages are `boto3` 1.45.5, `botocore` 1.45.5, `certifi` 2026.11.20, `charset-normalizer` 3.5.3, `click` 8.5.1, `idna` 3.22, `importlib-metadata` 10.2.0, `jmespath` 1.1.0, `lazy-importer` 0.1.0, `python-dateutil` 4.0.0, `requests` 2.34.2, `s3transfer` 0.19.4, `tzdata` 2026.6, `uritemplate` 4.2.0, `urllib3` 2.8.1 and `zipp` 4.1.2.
- The action runs version 7.1.0 of `actions/setup-python`, referenced by commit SHA instead of by the `v7` tag.
- The README recommends referencing the action by the commit SHA of a release, with the version in a trailing comment, rather than by the floating `v1` tag, and shows how to let Dependabot keep the pin current.
- Releases of this repository are published by the `Release` workflow when a `vX.Y.Z` tag is pushed. A job that runs in the `release` environment, after a reviewer's approval, moves the floating major tag as a GitHub App dedicated to releases of this repository, replacing `nowactions/update-majorver`, and creates the GitHub release from `CHANGELOG.md`.
