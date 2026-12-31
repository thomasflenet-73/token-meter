#!/bin/zsh
# Snapshots of every page in light and dark, on a fresh test store filled from the fake logs
# in Fixtures/claude/projects (today is 2026-12-01, Paris time), in each language:
#   fr_FR  French words, French region      every page      <shots>/fr_FR/
#   en_US  English words, American region   every page      <shots>/en_US/
#   en_FR  English words, French region     Overview and Activity only (numbers and dates)
# Each PNG has a -layout.json (grid probes, tools/check-layout.swift). Then
# tools/read-shots.swift reads the text of every picture (-texts.json) and lists the lines
# cut by "…", and tools/strings.py shown looks for a text the same in French and English,
# a sentence written in the code.
# Usage: tools/snap.sh            all pages, all languages
#        APP_SNAPSHOT_PAGES=activite,settings tools/snap.sh
#        APP_SNAPSHOT_LOCALES=fr_FR tools/snap.sh      one language
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
#        LOT=<name> tools/snap.sh   that lot's build, shots in /tmp/TokenMeter-<name>-shots
set -u
source "${0:A:h}/env.sh"
quiet_app
store=/tmp/$tag-test.store
shots=/tmp/$tag-shots
rm -rf $shots
locales=(${(s:,:)${APP_SNAPSHOT_LOCALES:-fr_FR,en_US,en_FR}})
pages=${APP_SNAPSHOT_PAGES:-}
code=0
for locale in $locales; do
  only=$pages
  # English with a French region: the pages where numbers and dates matter most.
  [[ $locale == en_FR && -z $pages ]] && only=vueEnsemble,activite
  echo "== $locale${only:+ ($only)}"
  # A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
  rm -rf ~/Library/Saved\ Application\ State/org.tokenmeter.app.savedState
  rm -f $store $store-shm $store-wal
  # Its backups and repair files too: with a healthy backup, a missing store is restored, not new.
  rm -f $store.damaged*(N) $store.restoring $store.repair-notice /tmp/Backups/${store:t:r}-*(N)
# Ticket 07: its prices, its empty Codex home, an erase cut in the middle, the data checks.
rm -rf $store*.agents.json(N) $store.erasing $store-prices $store-codex $store-data $store-empty-folder $store-widget.json $store-LaunchAgents
  # Deleting it is not always enough: tools/skip-reopen.sh answers the alert if it shows.
  APP_LANGUAGE=${locale%%_*} APP_REGION=$locale APP_SNAPSHOT_PAGES=$only \
    APP_STORE=$store APP_SEED=1 APP_SNAPSHOT=$shots/$locale \
    APP_COMPTEUR="$repo/Fixtures/compteur/Compteur.sqlite" $app -ApplePersistenceIgnoreState YES "$@" &
  pid=$!
  "$repo/tools/skip-reopen.sh" $pid &
  ( sleep 1500 >/dev/null 2>&1; kill $pid 2>/dev/null && echo "stopped: no answer after 1500 s" ) &
  watchdog=$!
  wait $pid || code=1
  kill $watchdog 2>/dev/null
done
# What the pictures say, read back with Vision: cut lines, then texts the same in both languages.
swift "$repo/tools/read-shots.swift" $shots/*/*.png || code=1
if [[ -d $shots/fr_FR && -d $shots/en_US ]]; then
  python3 "$repo/tools/strings.py" shown $shots || code=1
fi
exit $code
