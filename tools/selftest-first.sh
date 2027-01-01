#!/bin/zsh
# The first launch (ticket 14), which the self-test cannot see: its store is already filled.
#   empty   a Mac without agents, then the first journal appears: the figures come without a click
#   logs    journals are there: the welcome shows once, one click, the figures; then About
#   codex   the same with Codex alone
#   keys    Tab alone reaches the sidebar, the lists and the map
#   voice   what VoiceOver reads on every page: no figure without its unit (APP_VOICE=1 prints it all)
# The five run at the same time, each on its own store in /tmp. LOT=<name> uses that lot's build.
# Usage: tools/selftest-first.sh [empty] [logs] [codex] [keys] [voice]
set -u
source "${0:A:h}/env.sh"
quiet_app
parts=($@); (( $#parts )) || parts=(empty logs codex keys voice)
out=$(mktemp -d)
launch() {
  local part=$1 language=$2 region=$3 store=/tmp/$tag-first-$1.store
  local logs=$store-logs codex=$store-codexhome mode=$part
  rm -rf $store*(N) /tmp/Backups/${store:t:r}-*(N)
  defaults delete org.tokenmeter.app.tests.${store:t:r} 2>/dev/null
  case $part in
    empty) mkdir -p $codex ;;
    codex) mode=logs; mkdir -p $logs; cp -R "$APP_CODEX_HOME" $codex ;;
    *) cp -R "$APP_LOGS" $logs; cp -R "$APP_CODEX_HOME" $codex ;;
  esac
  APP_FIRST_JOURNALS="$APP_LOGS" APP_SELFTEST_FIRST=$mode APP_WELCOME=$([[ $part == voice || $part == keys ]] || echo 1) \
    APP_LOGS=$logs APP_CODEX_HOME=$codex APP_LANGUAGE=$language APP_REGION=$region APP_STORE=$store \
    $app -ApplePersistenceIgnoreState YES --selftest > $out/$part 2>&1 &
  local pid=$!
  "$repo/tools/skip-reopen.sh" $pid &
  ( sleep 180 >/dev/null 2>&1; kill $pid 2>/dev/null && echo "stopped: no answer after 180 s" >> $out/$part ) &
  local watchdog=$!
  wait $pid; local result=$?
  kill $watchdog 2>/dev/null
  rm -rf $store*(N) /tmp/Backups/${store:t:r}-*(N)
  defaults delete org.tokenmeter.app.tests.${store:t:r} 2>/dev/null
  return $result
}
rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
typeset -A pids
for part in $parts; do
  case $part in
    logs|voice) launch $part en en_FR & ;;
    *) launch $part fr fr_FR & ;;
  esac
  started=$!
  pids+=($part $started)
done
code=0
for part in $parts; do
  wait $pids[$part] || code=1
  echo "== $part"; cat $out/$part
done
rm -rf $out
exit $code
