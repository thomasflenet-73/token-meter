#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp, on a copy of the fake logs
# (the test adds and deletes journals in the copy, never in Fixtures/), then launches the
# app a second time on the same store (S-007). Exit code 0 when every check passed.
# LOT=<name> uses that lot's build (see build.sh).
set -u
source "${0:A:h}/env.sh"
rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
store=/tmp/$tag-self.store
logs=/tmp/$tag-self-logs
rm -f $store $store-shm $store-wal
rm -rf $logs && cp -R "$APP_LOGS" $logs
export APP_REFERENCE="$repo/Fixtures/claude/reference.json"
export APP_LOGS=$logs
echo "first launch"
APP_STORE=$store $app --selftest || exit 1
echo "second launch, same database"
rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
APP_STORE=$store $app --selftest --second-launch
