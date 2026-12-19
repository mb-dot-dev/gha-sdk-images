#!/usr/bin/env bash
# Bump the pinned tool versions in the Dockerfile to their latest stable releases.
# Writes changed/branch/summary/body to $GITHUB_OUTPUT when set.
# Python is not touched (minor only, bumped by hand). Bun only moves to the latest patch of its
# current minor; bump the minor by hand.
set -euo pipefail

dockerfile=Dockerfile

gh_latest() {
  curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} \
    "https://api.github.com/repos/$1/releases/latest" | jq -re .tag_name | sed 's/^v//'
}

# AWS CLI v2 publishes tags only, no GitHub releases
aws_cli_latest() {
  git ls-remote --tags --refs https://github.com/aws/aws-cli 'refs/tags/2.*' \
    | sed 's#.*refs/tags/##' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1
}

# Latest stable patch of the Bun minor currently pinned in the Dockerfile
bun_latest_patch() {
  local minor
  minor=$(sed -nE 's#^ARG BUN_VERSION=([0-9]+\.[0-9]+)\..*$#\1#p' "$dockerfile")
  git ls-remote --tags --refs https://github.com/oven-sh/bun "refs/tags/bun-v${minor}.*" \
    | sed 's#.*refs/tags/bun-v##' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n1
}

dotnet_latest_sdk() {
  curl -fsSL "https://builds.dotnet.microsoft.com/dotnet/release-metadata/$1/releases.json" \
    | jq -re '."latest-sdk"'
}

nuget_latest_stable() {
  curl -fsSL "https://api.nuget.org/v3-flatcontainer/$1/index.json" \
    | jq -re '[.versions[] | select(test("-") | not)] | last'
}

# name | regex prefix before the version in the Dockerfile | latest version
tools=(
  "uv|astral-sh/uv:|$(gh_latest astral-sh/uv)"
  "AWS SAM CLI|ARG SAM_CLI_VERSION=|$(gh_latest aws/aws-sam-cli)"
  "AWS CLI|ARG AWS_CLI_VERSION=|$(aws_cli_latest)"
  ".NET 10 SDK|ARG DOTNET_10_SDK_VERSION=|$(dotnet_latest_sdk 10.0)"
  ".NET 11 SDK|ARG DOTNET_11_SDK_VERSION=|$(dotnet_latest_sdk 11.0)"
  "SonarScanner for .NET|ARG DOTNET_SONARSCANNER_VERSION=|$(nuget_latest_stable dotnet-sonarscanner)"
  "Bun|ARG BUN_VERSION=|$(bun_latest_patch)"
)

changes=()
body=$'| Tool | From | To |\n| --- | --- | --- |'
for entry in "${tools[@]}"; do
  IFS='|' read -r name prefix new <<<"$entry"
  if [[ ! $new =~ ^[0-9]+(\.[0-9]+)+$ ]]; then
    echo "Could not determine latest $name version (got '$new')" >&2
    exit 1
  fi
  cur=$(sed -nE "s#^.*${prefix}([0-9][0-9.]*).*\$#\\1#p" "$dockerfile" | head -n1)
  if [[ -z $cur ]]; then
    echo "Could not find current $name version in $dockerfile" >&2
    exit 1
  fi
  if [[ $cur != "$new" ]]; then
    sed -E "s#(${prefix})${cur//./\\.}#\\1${new}#" "$dockerfile" >"$dockerfile.tmp" && mv "$dockerfile.tmp" "$dockerfile"
    changes+=("$name $cur -> $new")
    body+=$'\n'"| $name | \`$cur\` | \`$new\` |"
  fi
  echo "$name: current $cur, latest $new"
done

changed=false
summary=""
branch=""
if ((${#changes[@]})); then
  changed=true
  summary=$(IFS=,; echo "${changes[*]}" | sed 's/,/, /g')
  # Deterministic branch per target version set, so re-runs don't open duplicate PRs
  branch="bot/update-versions-$(git diff -- "$dockerfile" | grep '^+[^+]' | git hash-object --stdin | cut -c1-10)"
fi

echo "changed=$changed${summary:+, $summary}"
if [[ -n ${GITHUB_OUTPUT:-} ]]; then
  {
    echo "changed=$changed"
    echo "branch=$branch"
    echo "summary=$summary"
    echo "body<<EOF_BODY"
    echo "$body"
    echo "EOF_BODY"
  } >>"$GITHUB_OUTPUT"
fi
