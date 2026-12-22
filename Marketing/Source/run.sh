#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export NODE_PATH="${NODE_PATH:-$HOME/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules}"
export CHROME="${CHROME:-$(find "$HOME/.cache/puppeteer/chrome-headless-shell" -type f -name chrome-headless-shell | head -1)}"
node Source/layout.cjs "$@"
