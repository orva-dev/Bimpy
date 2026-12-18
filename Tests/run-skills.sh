#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path "$PWD/.build/ModuleCache.noindex" Bimpy/SkillCatalog.swift Tests/SkillCatalogFixture.swift -o .build/SkillCatalogTests
.build/SkillCatalogTests
