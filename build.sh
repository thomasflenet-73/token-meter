#!/bin/zsh
# Builds Token Meter (every target, the widget included, so its code keeps compiling) and installs it to ~/Applications/Token Meter.app.
# Build products live in ~/Library/Developer/TokenMeter, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
#        LOT=<name> ./build.sh   build in a separate folder and install to
#                                ~/Library/Developer/TokenMeter/lots/<name>/Token Meter.app,
#                                so several builds can run side by side (no --open)
#
# The app is always signed without a certificate (ad hoc): a certificate
# carries its owner's name and is not made to share an app.
# The desktop widget and the login agent stay out of the app until ticket 13
# (Features in Sources/TokenMeter/Background.swift). When the widget goes in,
# compile the catalog into its .appex too: its Bundle.main is the extension.
set -euo pipefail
here=${0:A:h}
name="Token Meter"
exe="TokenMeter"
lot="${LOT:-}"
scratch="$HOME/Library/Developer/TokenMeter/build${lot:+-$lot}"
appdir="$HOME/Applications"
[[ -n "$lot" ]] && appdir="$HOME/Library/Developer/TokenMeter/lots/$lot"
if [[ -n "$lot" && " $* " == *" --open "* ]]; then echo "--open is for the main build only, not with LOT"; exit 1; fi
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
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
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
xattr -cr "$app"
codesign --force --sign - "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app (signed ad hoc)"

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
