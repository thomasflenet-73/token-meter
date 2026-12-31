#!/bin/zsh
# The whole speed measure of chapter 7 (ticket 09): a first read at 0.4 GB/s or
# more (4 GB in under 10 s), figures in under 1 s at the next launch, and no
# journal with a new modification date. The self-test runs a short form of it
# (300 MB) every time; this runs it on 4 GB, or on the real journals of this Mac.
#   tools/speed.sh            4 GB of fake Claude Code journals written in /tmp, then deleted
#   tools/speed.sh --mb 6000  another size
#   tools/speed.sh --real     the real journals (~/.claude/projects and ~/.codex), read only,
#                             into a store in /tmp that is deleted at the end
# LOT=<name> uses that lot's build. The app opens no window and takes no focus.
# Exit code 0 when every check passed.
set -u
source "${0:A:h}/env.sh"
quiet_app
mb=4000
real=0
while (( $# )); do
  case $1 in
    --mb) mb=$2; shift 2 ;;
    --real) real=1; shift ;;
    *) echo "usage: tools/speed.sh [--mb N] [--real]"; exit 2 ;;
  esac
done
store=/tmp/$tag-speed.store
empty=/tmp/$tag-speed-empty
cleanup() {
  # The real journals' figures stay nowhere: the store, its backups and its work folder go.
  rm -rf $store $store-shm $store-wal $store-speed $store*.agents.json(N) $store-prices $empty
  rm -f /tmp/Backups/${store:t:r}-*(N)
}
cleanup
mkdir -p $empty/projects $empty/codex
free=$(df -k /tmp | awk 'NR==2 {print $4}')
if (( real == 0 && free < mb * 1000 * 2 )); then
  echo "refused: $(( free / 1000 )) MB free in /tmp, $(( mb * 2 )) MB needed"
  exit 1
fi
extra=()
if (( real )); then
  extra=(APP_SPEED_LOGS=$HOME/.claude/projects APP_SPEED_CODEX=$HOME/.codex)
  echo "real journals, read only"
else
  echo "$mb MB of fake journals in /tmp"
fi
env APP_LOGS=$empty/projects APP_CODEX_HOME=$empty/codex APP_STORE=$store \
  APP_LANGUAGE=en APP_REGION=en_FR APP_SELFTEST_SPEED_ONLY=$mb $extra \
  $app -ApplePersistenceIgnoreState YES --selftest &
pid=$!
"$repo/tools/skip-reopen.sh" $pid &
( sleep 900 >/dev/null 2>&1; kill $pid 2>/dev/null && echo "stopped: no answer after 900 s" ) &
watchdog=$!
wait $pid
result=$?
kill $watchdog 2>/dev/null
cleanup
exit $result
