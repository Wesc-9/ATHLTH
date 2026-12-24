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
# The phone and the Watch job save to the same branch.
for attempt in 1 2 3 4; do
  git push -q origin HEAD:store-screenshots && exit 0
  git fetch -q origin store-screenshots
  git rebase -q --autostash FETCH_HEAD
done
exit 1
