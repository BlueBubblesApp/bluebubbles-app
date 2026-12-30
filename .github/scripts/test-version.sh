#!/usr/bin/env bash
# Prints the version of the desktop-builds.yml test run with the given run number, or nothing if there's no release to
# count from. See the version job in desktop-builds.yml. Needs GH_TOKEN and a checkout with tags.
set -e

# Highest version first; skips Android-only and pre-release (-) tags.
tag=$(git tag -l 'v*+*' --sort=-v:refname | awk '!/-|android/ && !t { t = $0 } END { print t }')
if [ -z "$tag" ]; then
  echo "::warning::No desktop release tag found; keeping the checked-in version." >&2
  exit 0
fi
tag_run=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/desktop-builds.yml/runs?head_sha=$(git rev-list -n 1 "$tag")" \
  --jq '[.workflow_runs[].run_number] | min // empty') || tag_run=''
if [ -z "$tag_run" ]; then
  # e.g. a fork, whose run history doesn't include the tag's build.
  echo "::warning::No desktop-builds run found for $tag; keeping the checked-in version." >&2
  exit 0
fi
base=${tag#v}
version="${base%%+*}.$(($1 - tag_run))"
# It comes from a tag name and ends up in shell, sed and Python later, so allow only the expected shape.
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "::error::The test version built from the newest desktop tag isn't N.N.N.N." >&2
  exit 1
fi
echo "$version"
