#!/bin/zsh
# Builds NotchPress and installs it to ~/Applications/NotchPress.app.
# Build products live in ~/Library/Developer/NotchPress, outside the repo.
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
#
# WordPress.com sign-in needs your own WordPress.com app (https://developer.wordpress.com/apps/).
# Put its values in Secrets.local.json (ignored by git) or in the environment:
#   { "WPCOM_CLIENT_ID": "...", "WPCOM_CLIENT_SECRET": "...", "WPCOM_REDIRECT_URI": "...", "WPCOM_BROKER_URL": "" }
# Without them the app still works with self-hosted sites through Application Passwords.
set -euo pipefail
here=${0:A:h}
name="NotchPress"
scratch="$HOME/Library/Developer/$name/build"
config=release
[[ " $* " == *" --debug "* ]] && config=debug

identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

swift build -c $config --package-path "$here" --scratch-path "$scratch" --product "$name" 2>&1 | grep -E "error|warning: unre|Build complete" | grep -v "^\[" || true
bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build -c $config --package-path "$here" --scratch-path "$scratch" --product "$name" 2>&1 | grep -E "error" | head -30
  exit 1
fi

secret() {
  local key=$1 value="${(P)1:-}"
  if [[ -z "$value" && -f "$here/Secrets.local.json" ]]; then
    value=$(/usr/bin/plutil -extract "$key" raw -o - "$here/Secrets.local.json" 2>/dev/null || true)
  fi
  print -r -- "$value"
}

app="$HOME/Applications/$name.app"
mkdir -p "$HOME/Applications"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
# SwiftPM resource bundles (KeyboardShortcuts localizations) sit next to the binary.
for bundle in "$scratch/$config"/*.bundle(N); do cp -R "$bundle" "$app/Contents/Resources/"; done
plist="$app/Contents/Info.plist"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$plist"
for pair in NPWPComClientID:WPCOM_CLIENT_ID NPWPComClientSecret:WPCOM_CLIENT_SECRET NPWPComRedirectURI:WPCOM_REDIRECT_URI NPWPComBrokerURL:WPCOM_BROKER_URL; do
  /usr/bin/plutil -replace "${pair%%:*}" -string "$(secret "${pair##*:}")" "$plist"
done
if [[ -f "$here/Resources/AppIcon.icns" ]]; then cp -X "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"; fi
[[ -f "$here/Resources/Assets.car" ]] && cp -X "$here/Resources/Assets.car" "$app/Contents/Resources/"
xattr -cr "$app"
codesign --force --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  pkill -x "$name" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
