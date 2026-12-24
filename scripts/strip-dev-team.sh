#!/usr/bin/env bash
# Strip the local Xcode signing team before commit. Re-picking a team
# in Xcode rewrites project.pbxproj with DEVELOPMENT_TEAM lines; they
# must never reach the public repo.
set -euo pipefail
PBX="ios/MuseSwitcher.xcodeproj/project.pbxproj"
if [ -f "$PBX" ] && grep -q 'DEVELOPMENT_TEAM' "$PBX"; then
  if [ "$(uname)" = "Darwin" ]; then
    sed -i '' '/DEVELOPMENT_TEAM/d' "$PBX"
  else
    sed -i '/DEVELOPMENT_TEAM/d' "$PBX"
  fi
  echo "Stripped DEVELOPMENT_TEAM from $PBX"
fi
! grep -q 'DEVELOPMENT_TEAM' "$PBX"
