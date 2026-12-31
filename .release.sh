#!/usr/bin/env bash

# grel release hook, sourced by `ggrel <x.y.z>` / `grel <x.y.z>`
# https://github.com/unamatasanatarai/gemini-dev-tools/blob/master/ggrel
#
# grel runs TEST_CMD, commits the VERSION bump, runs BUILD_CMD, then tags, pushes and
# creates the GitHub release with RELEASE_ASSETS attached. build_dmg.sh increments
# BUILD_NUMBER, so it is folded into the version-bump commit before the tag is created.

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${script_dir}/scripts/config.sh"

TEST_CMD="./scripts/test.sh"
BUILD_CMD="./scripts/build_dmg.sh && git add -- BUILD_NUMBER && git commit --amend --no-edit"
RELEASE_ASSETS=("build/${APP_NAME}-\${version}.dmg")
