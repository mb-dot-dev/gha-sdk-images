#!/usr/bin/env bash
# Commit working-tree changes to a bot branch, push it and open a GitHub PR.
# Required env: GH_TOKEN (for gh), BRANCH, SUMMARY, BODY
set -euo pipefail

title="build(deps): update ${SUMMARY}"

if [[ -n $(gh pr list --head "$BRANCH" --state open --json number -q '.[].number') ]]; then
  echo "An open PR for $BRANCH already exists."
  exit 0
fi

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git checkout -b "$BRANCH"
git commit -am "$title"
# Force: a previous run may have pushed the branch but failed to open the PR
git push --force origin "$BRANCH"

gh pr create --base main --head "$BRANCH" --title "$title" \
  --body "$(printf 'Automated bump of pinned versions.\n\n%s\n' "$BODY")"
