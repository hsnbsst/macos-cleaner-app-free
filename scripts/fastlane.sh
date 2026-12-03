#!/bin/bash
set -euo pipefail
PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
if [ -f "$PROJECT/.local/signing.env" ]; then source "$PROJECT/.local/signing.env"; fi
export BUNDLE_GEMFILE="$PROJECT/Gemfile"
export BUNDLE_PATH="${YERAC_BUNDLE_PATH:-$PROJECT/.local/fastlane/gems}"
export BUNDLE_USER_HOME="$PROJECT/.local/fastlane/bundler"
export BUNDLE_APP_CONFIG="$PROJECT/.local/fastlane/bundle-config"
export FASTLANE_SKIP_UPDATE_CHECK=1 FASTLANE_OPT_OUT_USAGE=1 FASTLANE_SKIP_DOCS=1
cd "$PROJECT"
if [ "${1:-}" = install ]; then
    shift
    exec ruby -e 'load Gem.bin_path("bundler", "bundle")' -- install "$@"
fi
exec ruby -e 'load Gem.bin_path("bundler", "bundle")' -- exec fastlane "$@"
