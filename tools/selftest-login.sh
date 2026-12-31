#!/bin/zsh
# Token Meter as it starts at login (--fond), on a test store: no window, the widget's
# file is written all the same, and opening the app again brings its window.
# The self-test cannot see this: it starts with a window. LOT=<name> uses that lot's build.
set -u
source "${0:A:h}/env.sh"
quiet_app
store=/tmp/$tag-login.store
clean() { rm -rf $store*(N) /tmp/Backups/${store:t:r}-*(N) }
clean
tool=$(mktemp -d)/check-login
swiftc "$repo/tools/check-login.swift" -o $tool || exit 1
# The login file is on, and names a program that is gone: the app must correct it.
agents=$store-LaunchAgents; plist=$agents/org.tokenmeter.app.login.plist
mkdir -p $agents
plutil -create xml1 $plist && plutil -insert ProgramArguments -json '["/Users/demo/gone/TokenMeter","--login"]' $plist
APP_STORE=$store $app -ApplePersistenceIgnoreState YES --fond &
pid=$!
trap 'kill $pid 2>/dev/null; wait $pid 2>/dev/null; clean; rm -rf ${tool:h}' EXIT
code=0
check() { if [[ $2 == 1 ]]; then echo "PASS $1"; else echo "FAIL $1 ${3:-}"; code=1; fi }
for i in {1..60}; do [[ -s $store-widget.json ]] && grep -q '"name"' $store-widget.json && break; sleep 0.25; done
grep -q '"name"' $store-widget.json 2>/dev/null && ok=1 || ok=0
check "S-026 started at login, the widget gets its figures" $ok
# The first window is born transparent and closed within half a second, sometimes after the
# widget's file: wait for it to go (3 s at most), then make sure none comes back for 2 s.
for i in {1..12}; do seen=$($tool windows $pid); (( seen == 0 )) && break; sleep 0.25; done
for i in {1..8}; do (( seen == 0 )) || break; sleep 0.25; seen=$($tool windows $pid); done
check "S-026 started at login, no window stays open" $(( seen == 0 )) "$seen windows"
$tool reopen $pid
for i in {1..40}; do seen=$($tool windows $pid); (( seen > 0 )) && break; sleep 0.25; done
check "S-026 opening the app then brings its window" $(( seen > 0 ))
[[ $(plutil -extract ProgramArguments.0 raw $plist) == $app ]] && ok=1 || ok=0
check "S-026 the login file follows an app that moved" $ok
exit $code
