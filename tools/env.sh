# Shared paths for the test scripts. Source it: `source "${0:A:h}/env.sh"`.
# LOT=<name> keeps a parallel build apart: its own build folder, app copy, stores and snapshots.
repo=${0:A:h:h}
lot="${LOT:-}"
if [[ -n "$lot" ]]; then
  app=~/Library/Developer/TokenMeter/lots/$lot/Token\ Meter.app/Contents/MacOS/TokenMeter
else
  app=~/Applications/Token\ Meter.app/Contents/MacOS/TokenMeter
fi
tag="TokenMeter${lot:+-$lot}"
# Snapshots and the self-test read the fake logs, never the real ones, on a fixed day and time zone.
export APP_LOGS="${APP_LOGS:-$repo/Fixtures/claude/projects}"
# Ticket 08: Codex's fake home too, so both agents show (APP_CODEX_HOME= leaves it empty: one agent).
export APP_CODEX_HOME="${APP_CODEX_HOME-$repo/Fixtures/codex/home}"
export APP_TODAY="${APP_TODAY:-2026-12-01}"
export TZ="${TZ_OVERRIDE:-Europe/Paris}"
