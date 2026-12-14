#!/bin/bash
# One command for the repetitive release work.
#
#   bash Tools/release_all.sh "Commit message" [options]
#
# Options:
#   --bump X.Y.Z   set MARKETING_VERSION to X.Y.Z and increase the build number by 1
#   --release      also create the GitHub release (needs the gh CLI, logged in)
#   --no-archive   skip the App Store archive
#   --no-push      commit but do not push
#
# Steps (stops at the first failure, so nothing is committed or pushed after a failed build):
#   1. optional version bump
#   2. build both DMGs (GitHub + App Store variant)   -> dmg/
#   3. build the App Store archive                     -> build/release/SimpleScreenShot-AppStore.xcarchive
#   4. remove old junk (old DMGs, temporary build folders)
#   5. commit all changes with your message
#   6. push to GitHub, and optionally publish the release
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd "$(dirname "$0")/.."

MESSAGE=""; BUMP=""; RELEASE=0; ARCHIVE=1; PUSH=1
while [ $# -gt 0 ]; do
  case "$1" in
    --bump) BUMP="${2:?--bump needs a version, e.g. 1.1.1}"; shift 2 ;;
    --release) RELEASE=1; shift ;;
    --no-archive) ARCHIVE=0; shift ;;
    --no-push) PUSH=0; shift ;;
    -*) echo "Unknown option: $1"; exit 1 ;;
    *) MESSAGE="$1"; shift ;;
  esac
done
[ -n "$MESSAGE" ] || { echo 'Usage: bash Tools/release_all.sh "Commit message" [--bump X.Y.Z] [--release] [--no-archive] [--no-push]'; exit 1; }

PROJECT="SimpleScreenShot.xcodeproj/project.xcproj"

# 1. Version bump
if [ -n "$BUMP" ]; then
  CURRENT_BUILD="$(grep -m1 '"CURRENT_PROJECT_VERSION"' "$PROJECT" | sed 's/.*: "\(.*\)".*/\1/')"
  NEW_BUILD=$((CURRENT_BUILD + 1))
  sed -i '' "s/\"MARKETING_VERSION\": \"[^\"]*\"/\"MARKETING_VERSION\": \"$BUMP\"/" "$PROJECT"
  sed -i '' "s/\"CURRENT_PROJECT_VERSION\": \"[^\"]*\"/\"CURRENT_PROJECT_VERSION\": \"$NEW_BUILD\"/" "$PROJECT"
  echo "==> Version $BUMP (build $NEW_BUILD)"
fi
VERSION="$(grep -m1 '"MARKETING_VERSION"' "$PROJECT" | sed 's/.*: "\(.*\)".*/\1/')"

# 2. DMGs
echo "==> Building DMGs for $VERSION"
bash Tools/build_release.sh
GH_DMG="dmg/SimpleScreenShot-$VERSION-macOS-arm64.dmg"
test -f "$GH_DMG" || { echo "Missing $GH_DMG"; exit 1; }

# 3. App Store archive
if [ "$ARCHIVE" = 1 ]; then
  echo "==> Building the App Store archive"
  rm -rf build/release/SimpleScreenShot-AppStore.xcarchive
  bash Tools/build_release.sh archive
fi

# 4. Clean old junk, keeping the current version's DMGs and the archive
echo "==> Cleaning old files"
for f in dmg/SimpleScreenShot-*.dmg SimpleScreenShot-*.dmg; do
  [ -e "$f" ] || continue
  case "$f" in *"-$VERSION-"*) ;; *) echo "    removing $f"; rm -f "$f" ;; esac
done
rm -rf build/release/DerivedData-github build/release/DerivedData-appstore \
       build/release/stage-github build/release/stage-appstore

# 5. Commit
echo "==> Committing"
git add -A
if git diff --cached --quiet; then
  echo "    nothing to commit"
else
  git commit -m "$MESSAGE" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
fi

# 6. Push and release
if [ "$PUSH" = 1 ]; then
  echo "==> Pushing"
  git push origin main
fi
if [ "$RELEASE" = 1 ]; then
  echo "==> Publishing GitHub release v$VERSION"
  gh release create "v$VERSION" "$GH_DMG" --title "v$VERSION" --notes "$MESSAGE"
fi

echo
echo "Done. Version $VERSION"
echo "  GitHub DMG : $GH_DMG"
[ "$ARCHIVE" = 1 ] && echo "  App Store  : build/release/SimpleScreenShot-AppStore.xcarchive (Xcode > Window > Organizer > Distribute App)"
exit 0
