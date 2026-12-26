#!/bin/zsh
# Snapshots of every page in light and dark, on a fresh test store filled from the fake logs
# in Fixtures/claude/projects (today is 2026-12-01, Paris time).
# Usage: tools/snap.sh            all pages
#        APP_SNAPSHOT_PAGES=activite,settings tools/snap.sh
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
#        LOT=<name> tools/snap.sh   that lot's build, shots in /tmp/TokenMeter-<name>-shots
set -u
source "${0:A:h}/env.sh"
store=/tmp/$tag-test.store
shots=/tmp/$tag-shots
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
rm -f $store $store-shm $store-wal
rm -rf $shots
APP_STORE=$store APP_SEED=1 APP_SNAPSHOT=$shots $app "$@"
