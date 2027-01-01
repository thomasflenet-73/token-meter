#!/bin/zsh
# Builds Token Meter and its desktop widget, and installs it to ~/Applications/Token Meter.app.
# Build products live in ~/Library/Developer/TokenMeter, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
#        LOT=<name> ./build.sh   build in a separate folder and install to
#                                ~/Library/Developer/TokenMeter/lots/<name>/Token Meter.app,
#                                so several builds can run side by side (no --open)
#        PACKAGE=<folder> ./build.sh
#                                the app to share, written in <folder> and nowhere else:
#                                complete, with its widget (tools/release.sh)
#        APP_VERSION=0.9 ./build.sh
#                                another version number than Info.plist.in (a rehearsal)
#
# The app is always signed without a certificate (ad hoc): a certificate
# carries its owner's name and is not made to share an app.
# Each signature also names the app by its identifier alone (-r), so macOS sees
# the next version as the same app: without a certificate, it would otherwise
# go by the exact bytes, which change at every build.
#
# The desktop widget goes in Contents/PlugIns. A lot's copy keeps it beside the
# app instead (lots/<name>/TokenMeterWidget.appex), so the widget gallery never
# shows two Token Meters.
set -euo pipefail
here=${0:A:h}
name="Token Meter"
exe="TokenMeter"
lot="${LOT:-}"
scratch="$HOME/Library/Developer/TokenMeter/build${lot:+-$lot}"
appdir="$HOME/Applications"
[[ -n "$lot" ]] && appdir="$HOME/Library/Developer/TokenMeter/lots/$lot"
package="${PACKAGE:-}"
[[ -n "$package" ]] && appdir="$package"
if [[ -n "$lot$package" && " $* " == *" --open "* ]]; then echo "--open is for the main build only, not with LOT or PACKAGE"; exit 1; fi
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# The program must not keep the folder it was built in (it holds the name of
# the person's account): source paths are written relative to the repo.
prefix_map=(-Xswiftc -file-prefix-map -Xswiftc "$here=.")

build_log=$(mktemp)
build_ok=1
swift build -c "$config" --package-path "$here" --scratch-path "$scratch" "${prefix_map[@]}" > "$build_log" 2>&1 || build_ok=0
grep -E "error|warning|Build complete" "$build_log" | grep -v "^\[" || true
rm -f "$build_log"
[[ "$build_ok" == 1 ]] || { echo "build failed"; exit 1; }
bin="$scratch/$config/$exe"
widget_bin="$scratch/$config/TokenMeterWidget"
[[ -x "$bin" && -x "$widget_bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build -c $config --package-path "$here" --scratch-path "$scratch" "${prefix_map[@]}" 2>&1 | grep -E "error" | head -20
  exit 1
fi

app="$appdir/$name.app"
mkdir -p "$appdir"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$exe"
# The debug map at the end of the program lists the build folders: drop it.
strip -S "$app/Contents/MacOS/$exe"
build_number=$(date +%Y%m%d%H%M)
sed -e "s/__BUILD__/$build_number/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
[[ -n "${APP_VERSION:-}" ]] && plutil -replace CFBundleShortVersionString -string "$APP_VERSION" "$app/Contents/Info.plist"
# The icon: Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
# The words: Localization/Localizable.xcstrings -> Resources/en.lproj and fr.lproj
# (Localizable.strings and .stringsdict). The app picks the Mac's language.
xcrun xcstringstool compile "$here/Localization/Localizable.xcstrings" --output-directory "$app/Contents/Resources" \
  || { echo "build failed: the catalog of words does not compile"; exit 1; }
# The licenses that ask to travel with the program (Zstandard's BSD, MIT notices): in Resources.
cp -X "$here/LICENSE" "$app/Contents/Resources/LICENSE.txt"
cp -X "$here/CREDITS.md" "$app/Contents/Resources/CREDITS.md"
cp -X "$here/Sources/CZstd/LICENSE" "$app/Contents/Resources/Zstandard-LICENSE.txt"
# The widget: an extension with its own Info.plist, words and sandbox. Signed first: the app's signature covers it.
widget="$app/Contents/PlugIns/TokenMeterWidget.appex"
[[ -n "$lot" && -z "$package" ]] && widget="$appdir/TokenMeterWidget.appex"
rm -rf "$widget"
mkdir -p "$widget/Contents/MacOS" "$widget/Contents/Resources"
cp "$widget_bin" "$widget/Contents/MacOS/TokenMeterWidget"
strip -S "$widget/Contents/MacOS/TokenMeterWidget"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
sed -e "s/__BUILD__/$build_number/" -e "s/__VERSION__/$version/" "$here/Bundle/Widget-Info.plist.in" > "$widget/Contents/Info.plist"
# Its Bundle.main is the extension: without the words here, it would be in English on a French Mac.
cp -R "$app/Contents/Resources/en.lproj" "$app/Contents/Resources/fr.lproj" "$widget/Contents/Resources/"
xattr -cr "$app" "$widget"
sign() {  # sign <bundle> <identifier> [options]
  local target=$1 id=$2; shift 2
  codesign --force --sign - -r="designated => identifier \"$id\"" "$@" "$target" 2>&1 | grep -v "replacing existing signature" || true
  codesign --verify --strict "$target" || { echo "build failed: $target is not signed"; exit 1; }
}
sign "$widget" org.tokenmeter.app.widget --entitlements "$here/Bundle/Widget.entitlements"
sign "$app" org.tokenmeter.app
# macOS keeps the old widget running after an update, until it needs the memory: the new one takes its place.
[[ -z "$lot$package" ]] && { pkill -x TokenMeterWidget || true; }
echo "installed $app (signed ad hoc)"

# Closing its window does not quit Token Meter: an older version may still run.
if [[ -z "$lot$package" && " $* " != *" --open "* ]] && pgrep -qf "^$app/Contents/MacOS/$exe"; then
  echo "Token Meter is running in its older version: quit it (Command-Q) and open it again, or use --open"
fi

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
