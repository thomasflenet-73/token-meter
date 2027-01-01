#!/bin/zsh
# Prepares a version to share, shows what would be published, and stops. It sends nothing:
# the last lines are the commands to type once the person has said yes.
#
# Usage: tools/release.sh <version> "<what changes, in English>" "<the same in French>"
#        tools/release.sh --rehearsal <version> "<English>" "<French>"
#
# It refuses to go on when a check fails: the version number is wrong, already used or older
# than the last one, the work is not committed, a commit would carry an address that is not
# GitHub's anonymous one, a test fails, or a personal trace is found.
#
# A rehearsal needs neither the GitHub account nor the version in Info.plist.in, and works on
# any branch. Its formula reads the archives on this Mac: nothing it makes can be shared.
#
# Everything goes in ~/Library/Developer/TokenMeter/releases/<version>, once every check has
# passed. A rehearsal goes in /private/tmp/TokenMeter-releases/<version>: its formula names
# the folder, which must not hold the name of an account. RELEASES=<folder> for another place.
set -uo pipefail
here=${0:A:h:h}
cd "$here"
refuse() { echo "REFUSED $1" >&2; exit 1 }
ok() { echo "ok      $1" }

rehearsal=0
[[ "${1:-}" == --rehearsal ]] && { rehearsal=1; shift }
(( $# == 3 )) || { sed -n '5,6p' "$0" | cut -c3-; exit 2 }
version=$1 english=$2 french=$3
releases=$HOME/Library/Developer/TokenMeter/releases
(( rehearsal )) && releases=/private/tmp/TokenMeter-releases
out="${RELEASES:-$releases}/$version"
export LOT="${LOT:-release}"
logs=$(mktemp -d)
trap 'rm -rf $logs' EXIT

# 1. What takes no time.
[[ "$version" =~ '^[0-9]{1,6}(\.[0-9]{1,6}){1,3}$' ]] || refuse "« $version » is not a version number (1.0, 1.0.1)"
python3 - "$english" "$french" <<'PY' || exit 1
import sys
for name, text in zip(("English", "French"), sys.argv[1:]):
    wrong = ("is empty" if not text.strip() else
             "is longer than 240 characters: the app would not show it" if len(text) > 240 else
             "has a line break" if "\n" in text else
             "has a long dash" if "\u2014" in text or "\u2013" in text else None)
    if wrong:
        print("REFUSED the %s sentence %s" % (name, wrong), file=sys.stderr)
        sys.exit(1)
PY
account=$(sed -nE 's/.*static let account: String\? = "([A-Za-z0-9-]+)".*/\1/p' Sources/TokenMeterKit/ReleaseChecker.swift)
if (( ! rehearsal )); then
  [[ -n "$account" ]] || refuse "ReleaseSource.account is empty (ReleaseChecker.swift): the people who install this version would never hear of the next one"
  [[ "$(git branch --show-current)" == main ]] || refuse "a version is made from the main branch"
  written=$(sed -nE 's/.*<key>CFBundleShortVersionString<\/key><string>([^<]*)<.*/\1/p' Info.plist.in)
  [[ "$written" == "$version" ]] || refuse "Info.plist.in says version $written: write $version there, commit, and try again"
  email=$(git config user.email)
  [[ "${email:l}" =~ "^([0-9]+\+)?${account:l}@users\.noreply\.github\.com$" ]] || refuse "the commits of this repository are not signed with the anonymous address GitHub gives to $account (git config --local user.email)"
  # Once online, the history cannot be taken back: every commit counts, not only the next one.
  others=$(git log --format='%ae%n%ce' | sort -u | grep -viE "^([0-9]+\+)?${account}@users\.noreply\.github\.com$")
  [[ -z "$others" ]] || refuse "commits of the history carry another address than GitHub's anonymous one: ${(j:, :)${(f)others}}"
fi
[[ -z "$(git status --porcelain)" ]] || refuse "some work is not committed (git status)"

# The numbers already used: the tags here, and those online.
tags=$(git tag --list 'v*')
if (( ! rehearsal )); then
  page=$(curl -s -o /dev/null -m 20 -w '%{http_code}' "https://github.com/$account/token-meter")
  case "$page" in
    404) ;;   # nothing online yet: the first version
    200) online=$(GIT_TERMINAL_PROMPT=0 git ls-remote --tags "https://github.com/$account/token-meter.git" 2>/dev/null) \
           || refuse "the versions already online could not be read"
         tags+=$'\n'$(print -r -- "$online" | sed -nE 's#.*refs/tags/(v[^^]*)$#\1#p') ;;
    *) refuse "GitHub did not answer ($page): the versions already online could not be read" ;;
  esac
fi
python3 - "$version" ${(f)tags} <<'PY' || exit 1
import re, sys
def number(text):
    parts = [int(p) for p in text.split(".")]
    return tuple(parts + [0] * (4 - len(parts)))   # 1.0 is 1.0.0, as in the app
new = sys.argv[1]
used = [t[1:] for t in sys.argv[2:] if re.fullmatch(r"v\d+(\.\d+){0,3}", t)]
if any(number(u) == number(new) for u in used):
    sys.exit("REFUSED version %s already exists" % new)
later = [u for u in used if number(u) > number(new)]
if later:
    sys.exit("REFUSED version %s is older than %s, already made" % (new, max(later, key=number)))
PY
ok "version $version is free, the work is committed"

# 2. The traces of the repository and of its whole history.
# run <what> <command…>: its words only when it fails.
run() {
  local what=$1 log=$logs/${RANDOM}-${RANDOM}; shift
  "$@" > $log 2>&1 && { ok "$what"; return 0 }
  tail -40 $log >&2
  # The lines that name what failed may be far above the last ones.
  grep -E '✘|^FAIL|error:' $log | head -20 >&2
  echo "REFUSED $what: failed" >&2
  return 1
}
run "no personal trace in the files or the history" python3 tools/traces.py --repo-only || exit 1
run "the grid" tools/grid-lint.sh || exit 1

# 3. The build and the tests. What does not depend on the rest runs at the same time.
export APP_VERSION=$version
run "the unit tests" tools/test.sh & unit=$!
run "the build" ./build.sh; built=$?
wait $unit || exit 1
(( built == 0 )) || exit 1
# 4. The app to share, its package, its formula.
ready=$logs/ready staging=$logs/app
mkdir -p $ready/homebrew-apps/Formula || exit 1
run "the app to share, with its widget" env PACKAGE=$staging ./build.sh || exit 1
app="$staging/Token Meter.app"
[[ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" == "$version" ]] || refuse "the app does not say version $version"
packing=(--app "$app" --account "${account:-example}" --out $ready)
(( rehearsal )) && packing+=(--base-url "file://$out")
run "the package" python3 tools/package.py $packing || exit 1
mv $ready/token-meter.rb $ready/homebrew-apps/Formula/
python3 - "$version" "$english" "$french" > $ready/homebrew-apps/version.json <<'PY'
import datetime, json, sys
version, english, french = sys.argv[1:]
print(json.dumps({"version": version, "date": datetime.date.today().isoformat(),
                  "summary": {"en": english, "fr": french}}, ensure_ascii=False, indent=2))
PY
run "no personal trace in the app, the two archives, the formula" python3 tools/traces.py "$app" $ready/*.tar.gz $ready/homebrew-apps || exit 1

# 5. The app itself, run on fake logs, in invisible windows. About five minutes.
# The self-test starts with tools/strings.py check: every text in both languages.
run "the self-test of the app" tools/selftest.sh || exit 1
run "the start at login" tools/selftest-login.sh || exit 1
[[ -z "$(git status --porcelain)" ]] || refuse "the tests changed files of the repository (git status)"

# 6. What would be published, then stop.
rm -rf "$out"
mkdir -p "${out:h}" && mv $ready "$out" || exit 1
archives=("$out"/*.tar.gz)
commits=$(git rev-list --count HEAD)
{
  echo "Token Meter $version"
  echo
  echo "1. The repository token-meter, public: $(git ls-files | wc -l | tr -d ' ') files and the history, $commits commits, signed:"
  git log --format='     %an <%ae>%n     %cn <%ce>' | sort -u
  echo
  echo "2. The version v$version on GitHub, with two files:"
  for file in $archives; do echo "     ${file:t}  $(du -h "$file" | cut -f1 | tr -d ' ')  sha256 $(shasum -a 256 "$file" | cut -d' ' -f1)"; done
  echo
  echo "3. The repository homebrew-apps, public. version.json, what the app announces:"
  sed 's/^/     /' "$out/homebrew-apps/version.json"
  echo "   Formula/token-meter.rb:"
  sed 's/^/     /' "$out/homebrew-apps/Formula/token-meter.rb"
  echo
  if (( rehearsal )); then
    echo "This is a rehearsal: its formula reads files of this Mac, and nothing here can be published."
  else
    echo "Once the person has said yes, and not before:"
    if [[ "$page" == 404 ]]; then
      echo "     gh repo create $account/token-meter --public"
      echo "     gh repo create $account/homebrew-apps --public"
    fi
    echo "     git tag -a v$version -m \"Token Meter $version\""
    echo "     git push https://github.com/$account/token-meter.git main v$version"
    echo "     gh release create v$version --repo $account/token-meter --verify-tag --title \"Token Meter $version\" --notes ${(qq)english} ${(@qq)archives}"
    echo "   Then the formula, last: it is what people's apps and Homebrew read. Signed with the same address."
    echo "     git clone https://github.com/$account/homebrew-apps.git $out/tap"
    echo "     cp -R $out/homebrew-apps/ $out/tap/"
    echo "     git -C $out/tap add -A"
    echo "     git -C $out/tap -c user.name=\"$(git config user.name)\" -c user.email=$email commit -m \"Token Meter $version\""
    echo "     git -C $out/tap push origin HEAD"
  fi
} | tee "$out/TO-PUBLISH.txt"
echo
echo "STOPPED before publishing. Nothing was sent. Everything is in $out"
