# Token Meter en français et en anglais

Token Meter parle la langue du Mac : français si le Mac est en français, anglais sinon. Les nombres, les dates, les heures et le premier jour de la semaine suivent la région du Mac, à part de la langue (Réglages Système > Général > Langue et région). Un Mac en anglais avec une région française montre donc des mots anglais et des nombres français : « $1 234,50 », « Tuesday 1 December 2026 ».

## Où sont les mots

- Un seul catalogue : `Localization/Localizable.xcstrings`, au format d'Apple (celui qu'Xcode ouvre). L'anglais est la langue de base, le français sa traduction.
- La clé d'un texte est sa phrase anglaise, avec des trous : `"%@ on %@"`, `"%lld responses"`.
- `build.sh` compile le catalogue (`xcrun xcstringstool compile`) dans `Contents/Resources/en.lproj` et `fr.lproj`. L'app y prend la langue du Mac.
- `Lang` (`Sources/TokenMeterKit/Lang.swift`) réunit la langue et la région. L'app utilise `Lang.current` ; chaque test passe une langue fixe (`Langs.fr`, `Langs.enUS`, `Langs.enFR` dans `Tests/TokenMeterKitTests/TestLangs.swift`), jamais celle du Mac.
- `Formats` (`Sources/TokenMeterKit/Formats.swift`) écrit chaque nombre et chaque date avec les formats d'Apple. On n'écrit jamais un nombre, une date ou un pluriel à la main.

## Ajouter un texte

1. Écrire la phrase anglaise dans le code, entière, avec ses trous :
   - dans une vue : `Text("Busiest Hours")`, `Label("Copy Path", systemImage: …)`, `Button("Try Again") { … }` (SwiftUI la cherche dans le catalogue) ;
   - ailleurs : `String(localized: "Choose a project in the list.", comment: "…")` ;
   - dans `TokenMeterKit` : `lang.text("\(amount) on \(date)", comment: "…")`, avec `lang: Lang = .current` en paramètre de la fonction, pour que les tests choisissent la langue.
2. Mettre un `comment:` dès que la phrase seule ne dit pas où elle s'affiche ni ce que sont ses trous. C'est la seule aide du traducteur.
3. `LOT=xx python3 tools/strings.py sync` ajoute la phrase au catalogue, puis `tools/strings.py missing` liste celles qui n'ont pas de français.
4. `tools/strings.py set "Busiest Hours" "Heures les plus actives"` écrit le français. Pour un pluriel : `tools/strings.py set "%lld projects" --one "%lld projet" --other "%lld projets"`. Une phrase qui a un pluriel et d'autres trous se règle dans le catalogue avec une substitution (voir `"%@: %@ on average over %lld active days"`).
5. `LOT=xx python3 tools/strings.py check` doit dire `STRINGS PASS`.

Règles d'écriture :

- **Une phrase entière par texte, jamais des morceaux collés.** « 12,40 $ le mardi 3 novembre » est une seule clé `"%@ on %@"`, pas `amount + " le " + date` : l'ordre des mots change d'une langue à l'autre.
- **Les nombres passent par un trou**, jamais dans la clé : `"\(count) responses"`. Le catalogue choisit le singulier ou le pluriel selon la langue (le français met 0 au singulier, l'anglais au pluriel).
- **Aucun tiret cadratin ni demi-cadratin, pas de tiret entre deux espaces**, dans aucune langue : une virgule, un deux-points, des parenthèses ou un point. `check` le refuse.
- **Le français met une espace insécable avant « : »** (« Série en cours : 12 jours »). L'anglais n'en met pas.
- **Les titres, boutons et menus anglais prennent une majuscule à chaque mot** (« Busiest Hours »), les phrases et les étiquettes au premier mot seulement. Le français garde une seule majuscule.
- Les mots du glossaire (`docs/GLOSSARY.md`), dans les deux langues.

Un texte qui ressemble à des mots mais ne s'affiche jamais (un nom de dossier, un code interne, un nom propre) va dans `Localization/not-text.txt`, avec la raison.

## Changer un mot partout

`tools/strings.py rename LANG ANCIEN NOUVEAU` remplace un mot entier dans toutes les phrases d'une langue, en gardant sa majuscule :

- `tools/strings.py rename fr série suite` : « Série en cours » devient « Suite en cours », « Plus longue série » devient « Plus longue suite » ;
- `tools/strings.py rename en Streak Run` : « Current Streak » s'affiche « Current Run ». La clé reste « Current Streak » : le code ne change pas.

Ensuite : relire les accords en français (un mot masculin à la place d'un féminin change « aucune »), mettre à jour `docs/GLOSSARY.md`, reconstruire, et regarder les captures, car un mot plus long peut couper une ligne.

## Vérifier

- `LOT=xx tools/test.sh` : les formats et les phrases dans trois réglages (français, anglais des États-Unis, anglais avec une région française).
- `LOT=xx tools/selftest.sh` : `strings.py check` d'abord, puis l'app lancée en français (fr, fr_FR), puis en anglais avec une région française (en, en_FR). L'app choisit la langue d'un essai avec `APP_LANGUAGE` et `APP_REGION`, seulement avec `APP_STORE`. Passer `-AppleLanguages` en argument ne marche pas : SwiftUI n'ouvre alors aucune fenêtre.
- `LOT=xx tools/snap.sh` : chaque page dans `fr_FR/` et `en_US/` (et Vue d'ensemble et Activité dans `en_FR/`), en clair et en sombre. `tools/read-shots.swift` lit le texte de chaque image avec la reconnaissance de texte d'Apple et signale une ligne coupée par « … ». Il ne voit ni une coupure très courte (« 1… »), ni un mot coupé au milieu, ni une colonne rognée par le bord d'un tableau : regarder les captures reste nécessaire. `tools/strings.py shown` signale un texte identique dans les deux langues, signe d'une phrase écrite dans le code.

## Le widget

Le widget a son propre paquet (l'extension `.appex`), donc son propre `Bundle.main`. Quand le ticket 13 le met dans l'app, `build.sh` doit compiler le même catalogue dans les `Resources` de l'extension, sinon il s'affichera en anglais sur un Mac français.
