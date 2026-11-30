#!/bin/zsh
# Release Eva: build, notarize, staple, install locally, tag, push, and publish a GitHub release.
#
#   scripts/release.sh <build-number> [--no-install] [--no-publish]
#
# Needs: a clean main branch; the Developer ID identity and the notary keychain profile
# (EVA_NOTARY_PROFILE, default neat-canvas-notary); the gh-account launcher for publishing.
# Release notes come from docs/release-notes/<version>.md when present, else the commit log.
set -euo pipefail

build="${1:?usage: scripts/release.sh <build-number> [--no-install] [--no-publish]}"
install=1; publish=1
for arg in "${@:2}"; do
  case $arg in
    --no-install) install=0 ;;
    --no-publish) publish=0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

repo="${0:A:h:h}"
work="${EVA_BUILD_DIR:-${repo:h}/eva-build}"
profile="${EVA_NOTARY_PROFILE:-neat-canvas-notary}"
gh_account="${GH_ACCOUNT:-$HOME/.local/bin/gh-account}"
cd "$repo"

[[ -z "$(git status --porcelain)" ]] || { echo "Commit or stash changes first." >&2; exit 1; }
[[ "$(git branch --show-current)" == main ]] || { echo "Release from main." >&2; exit 1; }

version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw eva/Info.plist 2>/dev/null || echo 1.0)"
tag="v$version.$build"
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && { echo "Tag $tag already exists." >&2; exit 1; }

echo "== build $build"
zsh scripts/build-without-xcode.sh "$build"

echo "== notarize"
zip="$work/eva-$version-$build.zip"
rm -f "$zip"
ditto -c -k --keepParent "$work/app/eva.app" "$zip"
xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
xcrun stapler staple "$work/app/eva.app"
rm -f "$zip"
ditto -c -k --keepParent "$work/app/eva.app" "$zip"   # the stapled app is what ships
spctl -a -vv "$work/app/eva.app"

if (( install )); then
  echo "== install"
  pkill -x eva || true
  sleep 1
  rm -rf /Applications/eva.app
  ditto "$work/app/eva.app" /Applications/eva.app
  open /Applications/eva.app
fi

echo "== tag $tag"
git tag -a "$tag" -m "Eva $version ($build)"

if (( publish )); then
  echo "== push and publish"
  git push origin main "$tag"
  notes="$work/release-notes-$tag.md"
  if [[ -f "docs/release-notes/$version.$build.md" ]]; then
    cp "docs/release-notes/$version.$build.md" "$notes"
  else
    previous="$(git describe --tags --abbrev=0 "$tag^" 2>/dev/null || true)"
    { echo "Eva $version (build $build)"; echo; git log --format='- %s' ${previous:+$previous..}"$tag"; } > "$notes"
  fi
  env -u GIT_EDITOR "$gh_account" release create "$tag" "$zip" --title "Eva $version ($build)" --notes-file "$notes"
fi

echo "Released $tag: $zip"
