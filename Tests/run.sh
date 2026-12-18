#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path "$PWD/.build/ModuleCache.noindex" Bimpy/{Data,Usage,Media,Context,Continuity,SkillRecord,CouncilSnapshot,Transport,Agent}.swift Tests/{Core,CouncilFixture}.swift -o .build/CoreTests
.build/CoreTests
