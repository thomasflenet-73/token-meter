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
# Ticket 11: a made-up crash report for Help > Report a Problem, never this Mac's own.
export APP_CRASHES="${APP_CRASHES-$repo/Fixtures/crash}"
export APP_TODAY="${APP_TODAY:-2026-12-01}"
export TZ="${TZ_OVERRIDE:-Europe/Paris}"
# Test runs open windows while someone works on this Mac: they must stay invisible
# (Sources/TokenMeter/TestWindows.swift). An app built before that would show them in front.
quiet_app() {
  grep -q APP_SHOW_WINDOWS "$app" 2>/dev/null && return
  echo "refused: $app is missing, or shows the windows of a test run. Build it again: ${lot:+LOT=$lot }./build.sh"
  exit 1
}
