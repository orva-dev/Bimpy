#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path "$PWD/.build/ModuleCache.noindex" Bimpy/{Data,Transport,Agent}.swift Tests/Core.swift -o .build/CoreTests
.build/CoreTests
