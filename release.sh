#!/bin/bash
# Build and upload this fork to App Store Connect (TestFlight) as com.humaneers.nohideandseek.
#
#   ./release.sh            next build number, same version   1.0 (6) -> 1.0 (7)
#   ./release.sh patch      1.0 -> 1.0.1, next build number
#   ./release.sh minor      1.0.x -> 1.1.0, next build number
#   ./release.sh major      1.x.x -> 2.0.0, next build number
#
# This fork and Humaneers/no-seek upload to the same App Store Connect app, so they
# share one build counter: ~/Developer/.nohideandseek-build. The next build is one
# above the highest of that file and this project, so the two never collide.
# After a successful upload: RELEASES.log gets a line, then commit, tag and push.
set -euo pipefail
cd "$(dirname "$0")"

PBX=Queryable/Queryable.xcodeproj/project.pbxproj
COUNTER="$HOME/Developer/.nohideandseek-build"
MODELS=Queryable/Queryable/CoreMLModels

for m in ImageEncoder_mobileCLIP_s2.mlmodelc TextEncoder_mobileCLIP_s2.mlmodelc; do
  [[ -d "$MODELS/$m" ]] || { echo "Missing $MODELS/$m. Download it from the Google Drive link in README.md."; exit 1; }
done
[[ -z "$(git status --porcelain)" ]] || { echo "Commit or stash your changes first."; exit 1; }

version=$(grep -m1 -E 'MARKETING_VERSION = ' "$PBX" | sed -E 's/.*= (.*);/\1/')
current=$(grep -m1 -E 'CURRENT_PROJECT_VERSION = ' "$PBX" | sed -E 's/.*= (.*);/\1/')
shared=$(cat "$COUNTER" 2>/dev/null || echo 0)
build=$(( (current > shared ? current : shared) + 1 ))

if [[ $# -gt 0 ]]; then
  IFS=. read -r ma mi pa <<< "$version"
  mi=${mi:-0}; pa=${pa:-0}
  case "$1" in
    major) ma=$((ma + 1)); mi=0; pa=0 ;;
    minor) mi=$((mi + 1)); pa=0 ;;
    patch) pa=$((pa + 1)) ;;
    *) echo "usage: ./release.sh [patch|minor|major]"; exit 1 ;;
  esac
  version="$ma.$mi.$pa"
fi

sed -i '' -E "s/MARKETING_VERSION = [^;]*;/MARKETING_VERSION = $version;/; s/CURRENT_PROJECT_VERSION = [^;]*;/CURRENT_PROJECT_VERSION = $build;/" "$PBX"
echo "Releasing $version ($build)"

rm -rf build/Queryable.xcarchive build/export
xcodebuild -project Queryable/Queryable.xcodeproj -scheme Queryable -destination 'generic/platform=iOS' \
  -configuration Release -derivedDataPath build -archivePath build/Queryable.xcarchive \
  -allowProvisioningUpdates archive 2>&1 | grep -E " error: |ARCHIVE" | sort -u
[[ -d build/Queryable.xcarchive ]] || { git checkout -- "$PBX"; echo "Archive failed"; exit 1; }

out=$(xcodebuild -exportArchive -archivePath build/Queryable.xcarchive -exportOptionsPlist ExportOptions.plist \
  -exportPath build/export -allowProvisioningUpdates 2>&1)
if grep -q "EXPORT SUCCEEDED" <<< "$out"; then
  echo "$build" > "$COUNTER"
  echo "$(date '+%Y-%m-%d %H:%M %Z')  $version ($build)  uploaded" >> RELEASES.log
  git add "$PBX" RELEASES.log
  git commit -qm "Release $version ($build)"
  git tag "v$version-$build"
  git push -q origin HEAD "v$version-$build"
  echo "Uploaded $version ($build), committed, tagged v$version-$build, pushed"
else
  git checkout -- "$PBX"
  grep -E " error|EXPORT" <<< "$out"
  exit 1
fi
