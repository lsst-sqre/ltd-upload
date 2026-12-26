.PHONY: init
init:
	pip install --upgrade pip pre-commit
	pre-commit install

# Regenerate requirements.txt, the hash-locked dependencies that action.yaml
# installs, from requirements.in. The lock is universal: it covers every
# platform for Python 3.11, the version that action.yaml sets up. Releases
# published in the last seven days are left out.
.PHONY: update-deps
update-deps:
	uv pip compile --upgrade --universal --python-version 3.11 \
		--generate-hashes --exclude-newer "7 days" \
		--custom-compile-command "make update-deps" \
		--output-file requirements.txt requirements.in
