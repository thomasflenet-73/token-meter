#!/bin/zsh
# Only the window checks of ticket 03b (choosing a project at every width, and
# the path of ticket 01), ROUNDS times, in French then in English, on a fresh
# store in /tmp. For repeated runs without the whole self-test.
#   ROUNDS=3 LOT=03b tools/selftest-window.sh
# Exit code 0 when both languages pass; a crash ends with another code.
set -u
source "${0:A:h}/env.sh"
quiet_app
rounds=${ROUNDS:-3}
store=/tmp/$tag-window.store
logs=/tmp/$tag-window-logs
rm -rf $logs && cp -R "$APP_LOGS" $logs
export APP_LOGS=$logs
rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
rm -f $store $store-shm $store-wal $store.damaged*(N) $store.restoring $store.repair-notice /tmp/Backups/${store:t:r}-*(N)
code=0
for pair in "fr fr_FR" "en en_US"; do
  parts=(${=pair})
  echo "window checks, ${parts[1]} (${parts[2]}), $rounds rounds"
  rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
  # After a crash macOS asks to reopen the windows: skip-reopen.sh answers. A run that hangs is stopped.
  APP_LANGUAGE=${parts[1]} APP_REGION=${parts[2]} APP_SELFTEST_WINDOW_ONLY=$rounds APP_STORE=$store $app -ApplePersistenceIgnoreState YES --selftest &
  pid=$!
  "$repo/tools/skip-reopen.sh" $pid &
  ( sleep $(( 120 + rounds * 90 )) >/dev/null 2>&1; kill $pid 2>/dev/null && echo "stopped: no answer" ) &
  watchdog=$!
  wait $pid
  result=$?
  kill $watchdog 2>/dev/null
  (( result == 0 )) || { echo "exit code $result"; code=1; }
done
rm -f $store $store-shm $store-wal /tmp/Backups/${store:t:r}-*(N)
rm -rf $logs
exit $code
