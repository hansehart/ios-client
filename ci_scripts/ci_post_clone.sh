#!/bin/bash
# Prepares the project for Xcode Cloud, which runs this script after cloning.
# This file lives on the fork's testflight branch only.

set -euo pipefail

# TestFlight wants a unique pair of version and build number. Xcode Cloud counts
# its builds from 1, so they get a version of their own.
readonly VERSION=0.1.7

cd "$CI_PRIMARY_REPOSITORY_PATH"

if ! [[ "$CI_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "error: CI_TEAM_ID is not a ten-character team ID"
  exit 1
fi

project=NetBird.xcodeproj/project.pbxproj
perl -pi -e "
  s/(DEVELOPMENT_TEAM = )[^;]*;/\${1}$CI_TEAM_ID;/;
  s/(CURRENT_PROJECT_VERSION = )[^;]*;/\${1}$CI_BUILD_NUMBER;/;
  s/(MARKETING_VERSION = )[^;]*;/\${1}$VERSION;/;
" "$project"

cp ci_scripts/dummy-google-service.plist GoogleService-Info.plist

# The fork carries no release tags, and the SDK version comes from them.
git submodule update --init netbird-core
(
  cd netbird-core
  if [ "$(git rev-parse --is-shallow-repository)" = "true" ]; then
    git fetch --quiet --unshallow
  fi
  git fetch --quiet https://github.com/netbirdio/netbird.git 'refs/tags/v*:refs/tags/v*'
)

HOMEBREW_NO_AUTO_UPDATE=1 brew install go
GOTOOLCHAIN=$(awk '$1 == "toolchain" { print $2 }' netbird-core/go.mod)
export GOTOOLCHAIN

# The SDK script derives the release version in CI only, and knows CI by this
# variable.
GITHUB_ACTIONS=true ./build-go-lib.sh
