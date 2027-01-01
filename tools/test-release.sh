#!/bin/zsh
# Checks that tools/release.sh refuses what it must (P-032), and stops before publishing.
# Works in a small copy of this repository under /tmp, where the slow scripts (build, tests)
# are replaced by stand-ins that pass or fail at will: the gates are real, not what is behind.
# About a minute. Opens nothing, sends nothing.
set -u
here=${0:A:h:h}
work=$(mktemp -d /tmp/TokenMeter-release-test.XXXXXX)
work=${work:A}
trap 'rm -rf $work' EXIT
export LOT=release-test RELEASES=$work/releases TRACES_FILE=$work/list.txt
# A made-up forbidden word. Cut in two everywhere here: this file is searched too.
export WORD="zorg""lub"
echo $WORD > $TRACES_FILE
git clone -q --depth 1 "file://$here" $work/start || exit 1
# What is not committed yet is checked too.
cp "$here"/tools/{release.sh,package.py,traces.py} $work/start/tools/
cp "$here/Bundle/token-meter" $work/start/Bundle/
cd $work/start
for script in test selftest selftest-login; do
  print -r -- $'#!/bin/zsh\n[[ "${FAILS:-}" != '$script' ]]' > tools/$script.sh
done
cat > build.sh <<'STUB'
#!/bin/zsh
[[ "${FAILS:-}" == build ]] && exit 1
[[ -n "${PACKAGE:-}" ]] || exit 0
app="$PACKAGE/Token Meter.app/Contents"
mkdir -p "$app/MacOS"
cp /usr/bin/true "$app/MacOS/TokenMeter"
[[ "${FAILS:-}" == package ]] && { mkdir -p "$app/Resources"; echo $WORD > "$app/Resources/note.txt" }
sed -e 's/__BUILD__/1/' Info.plist.in > "$app/Info.plist"
plutil -replace CFBundleShortVersionString -string "$APP_VERSION" "$app/Info.plist"
codesign --force --sign - "$PACKAGE/Token Meter.app" 2>/dev/null
STUB
other="someone@"token-meter.invalid   # cut in two, for the same reason
me() { git -c user.name=Test -c user.email="noreply@"token-meter.invalid "$@" }
# A history of its own: the real commits carry the real account's address, which is not the one of these tests.
git checkout -q --orphan start && me commit -qam "stand-ins" && git remote remove origin
for branch in $(git branch --format='%(refname:short)' | grep -v '^start$'); do git branch -qD $branch; done
git branch -q -M start main
me tag v0.8

code=0
# refuses <what> <words expected> <setup> <arguments of release.sh…>: in a fresh copy.
refuses() {
  local what=$1 words=$2 setup=$3 text result; shift 3
  rm -rf $work/repo $RELEASES && cp -R $work/start $work/repo && cd $work/repo
  eval "$setup"
  text=$(tools/release.sh "$@" 2>&1); result=$?
  if (( result != 0 )) && [[ "$text" == *REFUSED*"$words"* && "$text" != *"STOPPED before"* && ! -e $RELEASES/$version/TO-PUBLISH.txt ]]; then
    echo "PASS refuses $what"
  else
    echo "FAIL refuses $what (exit $result): ${text[-400,-1]}"; code=1
  fi
}
version=0.9
go=(--rehearsal 0.9 "A sentence." "Une phrase.")
refuses "a number that is not a version" "not a version" "" --rehearsal 1.x "A." "B."
refuses "a version that exists" "already exists" "" --rehearsal 0.8 "A." "B."
refuses "a version that exists, written another way" "already exists" "" --rehearsal 0.8.0 "A." "B."
refuses "a version older than the last one" "older than 0.8" "" --rehearsal 0.7.9 "A." "B."
refuses "a sentence too long" "240" "" --rehearsal 0.9 "${(l:241::a:):-}" "B."
refuses "a missing French sentence" "French sentence is empty" "" --rehearsal 0.9 "A." " "
refuses "work that is not committed" "not committed" "echo x > new.txt" $go
refuses "a unit test that fails" "unit tests" "export FAILS=test" $go
refuses "a build that fails" "the build" "export FAILS=build" $go
refuses "a self-test that fails" "self-test" "export FAILS=selftest" $go
refuses "a start at login that fails" "start at login" "export FAILS=selftest-login" $go
refuses "a personal trace in the app" "in the app" "export FAILS=package" $go
unset FAILS
refuses "a personal trace in a file" "files or the history" "echo $WORD > a.txt; git add a.txt; me commit -qm a" $go
refuses "a personal trace removed since, still in the history" "files or the history" \
  "echo $WORD > a.txt; git add a.txt; me commit -qm a; git rm -q a.txt; me commit -qm b" $go
# For real, not a rehearsal.
refuses "to share without the GitHub account" "account is empty" \
  "sed -i '' -E 's/(account: String\\? = ).*/\\1nil/' Sources/TokenMeterKit/ReleaseChecker.swift; me commit -qam a --allow-empty" $go[2,-1]
account="sed -i '' -E 's/(account: String\\? = ).*/\\1\"example\"/' Sources/TokenMeterKit/ReleaseChecker.swift; git checkout -q -B main"
refuses "to share under another version than the app's" "Info.plist.in says" "$account; me commit -qam a" $go[2,-1]
plist="sed -i '' -E 's#(ShortVersionString</key><string>)[^<]*#\\10.9#' Info.plist.in"
refuses "to share commits with another address" "anonymous address" \
  "$account; $plist; me commit -qam a; git config user.email $other" $go[2,-1]
# A repository ready to share: one commit, GitHub's anonymous address. GitHub itself is a folder
# of this Mac, and a stand-in of curl answers for it.
github="1+example@"users.noreply.github.com
mkdir -p $work/bin $work/github
print -r -- $'#!/bin/zsh\necho -n $ANSWER' > $work/bin/curl && chmod +x $work/bin/curl
git clone -q --bare $work/start $work/github/token-meter.git   # holds v0.8
print -r -- "[url \"file://$work/github/\"]"$'\n\tinsteadOf = https://github.com/example/' > $work/gitconfig
ready="$account; $plist; git config user.name Test; git config user.email $github; git checkout -q --orphan fresh; git commit -qam a; git branch -q -M fresh main; git tag -d v0.8 >/dev/null"
export GIT_CONFIG_GLOBAL=$work/gitconfig ANSWER=200
path=($work/bin $path)
refuses "to share a history with another address" "history carry another address" \
  "$account; $plist; me commit -qam a; git config user.email $github" $go[2,-1]
refuses "a version already online" "already exists" "$ready; git -C $work/github/token-meter.git tag -f v0.9 >/dev/null" $go[2,-1]
git -C $work/github/token-meter.git tag -d v0.9 >/dev/null
export ANSWER=000
refuses "to share when GitHub does not answer" "GitHub did not answer" "$ready" $go[2,-1]

# For real, when all is well: the commands to publish, and nothing published.
export ANSWER=404
rm -rf $work/repo $RELEASES && cp -R $work/start $work/repo && cd $work/repo
eval "$ready"
text=$(tools/release.sh $go[2,-1] 2>&1); result=$?
if (( result == 0 )) && [[ "$text" == *"STOPPED before publishing"* && "$text" == *"gh repo create example/homebrew-apps"* \
    && "$text" == *"user.email=$github commit"* && "$text" == *"github.com/example/token-meter/releases/download/v0.9"* \
    && -z "$(git tag)" && "$(git -C $work/github/token-meter.git tag)" == v0.8 ]]; then
  echo "PASS prepares a version to share, and publishes nothing"
else
  echo "FAIL prepares a version to share (exit $result): ${text[-600,-1]}"; code=1
fi

# A rehearsal, when all is well: everything is ready, and nothing leaves.
rm -rf $work/repo $RELEASES && cp -R $work/start $work/repo && cd $work/repo
text=$(tools/release.sh $go 2>&1); result=$?
made=$(cd $RELEASES/0.9 2>/dev/null && print -l **/*(.N) | sort | tr '\n' ' ')
wanted="TO-PUBLISH.txt homebrew-apps/Formula/token-meter.rb homebrew-apps/version.json token-meter-0.9.all.bottle.tar.gz token-meter-0.9.tar.gz "
if (( result == 0 )) && [[ "$text" == *"STOPPED before publishing"* && "$made" == "$wanted" && "$(git tag)" == v0.8 ]]; then
  echo "PASS prepares everything, tags nothing, and stops"
else
  echo "FAIL prepares everything and stops (exit $result; made: $made): ${text[-600,-1]}"; code=1
fi
# The account's exact name may hold a forbidden word, and nothing else may.
# public <yes|no> <what> <text written in a file>
public() {
  rm -rf $work/repo && cp -R $work/start $work/repo && cd $work/repo
  sed -i '' -E "s/(account: String\\? = ).*/\\1\"$WORD-73\"/" Sources/TokenMeterKit/ReleaseChecker.swift
  print -r -- "$3" > a.txt
  git add -A; me commit -qm a
  python3 tools/traces.py --repo-only > /dev/null; local result=$?
  if [[ $1 == yes && $result == 0 || $1 == no && $result == 1 ]]; then echo "PASS $2"; else echo "FAIL $2 (exit $result)"; code=1; fi
}
public yes "accepts the exact name of the account" "brew install $WORD-73/apps/token-meter, https://github.com/$WORD-73"
public no "refuses the forbidden word alone, beside the account's name" "$WORD-73 $WORD"
public no "refuses a longer name" "$WORD-731"
public no "refuses the name with something before it" "my-$WORD-73"
public no "refuses a site of that name" "$WORD-73.fr"
public yes "accepts the name at the end of a sentence" "The account is $WORD-73."
public no "refuses the name in capitals" "${(U)WORD}-73"
public no "refuses the account's anonymous address in a file" "1+$WORD-73@"users.noreply.github.com

(( code == 0 )) && echo "RELEASE PASS" || echo "RELEASE FAIL"
exit $code
