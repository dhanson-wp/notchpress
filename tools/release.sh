#!/bin/zsh
# Packages NotchPress for a GitHub release: a universal app in a .dmg and a .zip, with checksums.
#
# Usage: tools/release.sh 0.1.0
#
# Output lands in ~/Library/Developer/NotchPress/dist, outside the repo. Your installed copy
# in ~/Applications is left alone.
#
# Signing, from the environment:
#   SIGN_IDENTITY   "Developer ID Application: Your Name (TEAMID)". Without it the app is ad hoc
#                   signed, and people have to approve it in System Settings on first launch.
#   NOTARY_PROFILE  a notarytool keychain profile. With a Developer ID identity, the .dmg is sent
#                   to Apple and stapled. Make the profile once with:
#                     xcrun notarytool store-credentials notchpress-notary
#                   It asks for your Apple ID, team ID, and an app-specific password, and keeps
#                   them in your keychain. Nothing secret goes in this repo.
#
# The release build never includes a WordPress.com app secret: Secrets.local.json and the
# WPCOM_* variables are ignored here. WordPress.com sign-in in downloaded copies goes through the
# NotchPress sign-in service (github.com/dhanson-wp/notchpress-site) instead. Its public values, the client ID, redirect
# URL and service URL, come from tools/wpcom-public.json. With any of them empty, the release has
# no WordPress.com sign-in, only Application Passwords.
set -euo pipefail
here=${0:A:h:h}
name="NotchPress"
version="${1:-}"
[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { echo "usage: tools/release.sh <version>, for example 0.1.0"; exit 1; }
# The Help pages ship with the release (the website builds them from this tag), so they must
# describe this version. docs-check stops on a page whose code changed but wasn't re-checked.
zsh "$here/tools/docs-check" "$version" || { echo "Fix the Help pages in docs/help first (see above)."; exit 1; }

dist="$HOME/Library/Developer/$name/dist"
stage="$dist/stage"
app="$stage/$name.app"
dmg="$dist/$name-$version.dmg"
zip="$dist/$name-$version.zip"
rm -rf "$dist"
mkdir -p "$stage"

identity="${SIGN_IDENTITY:--}"
# A clean copy of the tracked files, so nothing local (secrets, work in progress) gets in.
src="$dist/src"
mkdir -p "$src"
git -C "$here" archive HEAD | tar -x -C "$src"

public_config="$src/tools/wpcom-public.json"
wpcom=()
if [[ -f "$public_config" ]]; then
  if /usr/bin/plutil -extract WPCOM_CLIENT_SECRET raw -o - "$public_config" >/dev/null 2>&1; then
    echo "tools/wpcom-public.json must not hold a client secret"; exit 1
  fi
  pub() { /usr/bin/plutil -extract "$1" raw -o - "$public_config" 2>/dev/null || true; }
  client_id=$(pub WPCOM_CLIENT_ID) redirect=$(pub WPCOM_REDIRECT_URI) broker=$(pub WPCOM_BROKER_URL)
  if [[ -n "$client_id" && -n "$redirect" && "$broker" == https://* ]]; then
    wpcom=(WPCOM_CLIENT_ID="$client_id" WPCOM_REDIRECT_URI="$redirect" WPCOM_BROKER_URL="$broker")
  fi
fi
wpcom_signin="no"
(( ${#wpcom} )) && wpcom_signin="via ${broker}"

env -u WPCOM_CLIENT_ID -u WPCOM_CLIENT_SECRET -u WPCOM_REDIRECT_URI -u WPCOM_BROKER_URL \
  $wpcom NP_SCRATCH="$HOME/Library/Developer/$name/release-build" NP_APP_PATH="$app" NP_UNIVERSAL=1 NP_FRESH=1 NP_VERSION="$version" SIGN_IDENTITY="$identity" \
  "$src/build.sh"
rm -rf "$src"

codesign --verify --strict --deep "$app"
[[ "$(lipo -archs "$app/Contents/MacOS/$name" | tr ' ' '\n' | sort | tr '\n' ' ')" == "arm64 x86_64 " ]] || { echo "not a universal binary"; exit 1; }

ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "$name $version" -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg"
rm "$stage/Applications"

notarized=no
if [[ "$identity" == "Developer ID Application"* ]]; then
  codesign --force --sign "$identity" --timestamp "$dmg"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    xcrun stapler staple "$app"
    notarized=yes
  fi
fi

# The zip is made last so it carries the stapled app. Sparkle and Homebrew prefer a zip.
ditto -c -k --keepParent "$app" "$zip"
rm -rf "$stage"
(cd "$dist" && shasum -a 256 "${dmg:t}" "${zip:t}" > "$name-$version.sha256")

echo
echo "version    $version"
echo "signed     $identity"
echo "notarized  $notarized"
echo "wp.com     $wpcom_signin"
cat "$dist/$name-$version.sha256"
echo "files in   $dist"
