#!/bin/bash
# Commits only the finished pictures, never generated project files.
set -euo pipefail
test "${GITHUB_REF_NAME:-}" = "store-screenshots"
[ -d store-screenshots ] || exit 0
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git add store-screenshots
git diff --cached --quiet && exit 0
git commit -q -m "App Store pictures: $1 [skip ci]"
git push origin HEAD:store-screenshots
