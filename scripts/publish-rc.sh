#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(git branch --show-current) == release/v4.0.0-rc.2 ]] || { echo 'Switch to release/v4.0.0-rc.2'; exit 1; }
[[ -z $(git status --porcelain) ]] || { echo 'Commit or review local changes first'; exit 1; }
sha=$(git rev-parse HEAD)
git fetch origin release/v4.0.0-rc.2
[[ "$sha" == "$(git rev-parse origin/release/v4.0.0-rc.2)" ]] || { echo 'Push this exact commit first'; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
for workflow in macos.yml windows.yml; do
  name="Widget macOS RC"; [[ "$workflow" != windows.yml ]] || name="Widget Windows RC"
  run=$(gh run list --commit "$sha" --limit 50 --json databaseId,status,conclusion,workflowName --jq "[.[] | select(.workflowName==\"$name\" and .status==\"completed\" and .conclusion==\"success\")][0].databaseId // empty")
  [[ -n "$run" ]] || { echo "No successful $workflow run for $sha; check Actions and retry after passing builds."; exit 1; }
  gh run download "$run" --dir "$work/$workflow"
done
files=()
for name in Widget-macos-arm64 Widget-macos-x86_64 Widget-win-x64 Widget-win-arm64; do
  workflow=windows.yml; [[ "$name" != Widget-macos-* ]] || workflow=macos.yml
  file="$work/$workflow/$name/$name.zip"
  [[ -s "$file" ]] || { echo "Missing artifact $name"; exit 1; }
  unzip -tq "$file" >/dev/null
  files+=("$file")
done
if gh release view v4.0.0-rc.2 >/dev/null 2>&1; then echo 'Release already exists; no changes made.'; exit 1; fi
if [[ -n $(git ls-remote --tags origin refs/tags/v4.0.0-rc.2) ]]; then echo 'Tag already exists; verify it before releasing.'; exit 1; fi
gh release create v4.0.0-rc.2 --target "$sha" --prerelease --title 'Widget 4.0 RC 2 — macOS & Windows' --notes-file docs/TEST-REPORT.md "${files[@]}"
