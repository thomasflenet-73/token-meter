#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp, on a copy of the fake logs
# (the test adds and deletes journals in the copy, never in Fixtures/), then launches the
# app a second time on the same store (S-007). Exit code 0 when every check passed.
# The first launch runs in French (fr, fr_FR), the second in English with a
# French region (en, en_FR): the words follow the language, the numbers the region.
# Before both, tools/strings.py check: every sentence in the catalog, in English
# and French, and no text written in the code.
# LOT=<name> uses that lot's build (see build.sh).
set -u
source "${0:A:h}/env.sh"
quiet_app
python3 "$repo/tools/strings.py" check | grep -E "^(FAIL|STRINGS)"
(( ${pipestatus[1]} == 0 )) || exit 1
rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
store=/tmp/$tag-self.store
logs=/tmp/$tag-self-logs
rm -f $store $store-shm $store-wal
# Its backups and repair files too: with a healthy backup, a missing store is restored, not new.
rm -f $store.damaged*(N) $store.restoring $store.repair-notice /tmp/Backups/${store:t:r}-*(N)
# Ticket 07: its prices, its empty Codex home, an erase cut in the middle, the data checks.
rm -rf $store*.agents.json(N) $store.erasing $store-prices $store-codex $store-data $store-empty-folder $store-widget.json $store-LaunchAgents
rm -rf $logs && cp -R "$APP_LOGS" $logs
# Ticket 08: Codex is on too, on a copy of its fake home (never <store>-codex, which codexChecks empties).
# Fixtures/both/reference.json holds both agents' totals and each one's part (tools/reference-both.py).
codexhome=/tmp/$tag-self-codexhome
rm -rf $codexhome && cp -R "$APP_CODEX_HOME" $codexhome
export APP_REFERENCE="$repo/Fixtures/both/reference.json"
export APP_LOGS=$logs
export APP_CODEX_HOME=$codexhome
echo "first launch, in French"
# After a crash, macOS asks at the next launch whether to reopen the windows: skip-reopen.sh answers.
APP_LANGUAGE=fr APP_REGION=fr_FR APP_EXPECT_LANGUAGE=fr APP_EXPECT_REGION=fr_FR APP_STORE=$store $app -ApplePersistenceIgnoreState YES --selftest &
pid=$!
"$repo/tools/skip-reopen.sh" $pid &
( sleep 900 >/dev/null 2>&1; kill $pid 2>/dev/null && echo "stopped: no answer after 900 s" ) &
watchdog=$!
wait $pid
result=$?
kill $watchdog 2>/dev/null
# Stopped from outside (a force quit, a kill): its lines still in its buffer are lost, so say it.
(( result > 128 )) && echo "the app was stopped by signal $(( result - 128 )), not by the self-test"
(( result == 0 )) || exit 1
echo "second launch, same database, in English with a French region"
rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
APP_LANGUAGE=en APP_REGION=en_FR APP_EXPECT_LANGUAGE=en APP_EXPECT_REGION=en_FR APP_STORE=$store $app -ApplePersistenceIgnoreState YES --selftest --second-launch &
pid=$!
"$repo/tools/skip-reopen.sh" $pid &
( sleep 900 >/dev/null 2>&1; kill $pid 2>/dev/null && echo "stopped: no answer after 900 s" ) &
watchdog=$!
wait $pid
result=$?
kill $watchdog 2>/dev/null
(( result > 128 )) && echo "the app was stopped by signal $(( result - 128 )), not by the self-test"
exit $result
