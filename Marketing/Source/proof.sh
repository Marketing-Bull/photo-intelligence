#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer CLANG_MODULE_CACHE_PATH="$PWD/.build/cache"
mkdir -p .build/press
xcrun swiftc -disable-sandbox Sources/PhotoIntelligence/{Models,Services}/*.swift Marketing/Source/ReelProof.swift -o .build/press/proof >.build/press/proof.log 2>&1 || { grep -C 2 error: .build/press/proof.log; exit 1; }
.build/press/proof "$PWD/$1.mp4"
ffmpeg -loglevel error -i "$1.mp4" -vf 'fps=1/2,scale=180:320,tile=5x1' -frames:v 1 -y "$1.jpg"
