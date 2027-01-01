#!/usr/bin/env python3
"""The words of Token Meter, in English and French (docs/LANGUES.md).

One catalog holds every sentence: Localization/Localizable.xcstrings (Apple's
format, English base, French translation). The code writes English sentences
with holes (`Text("Last 7 Days")`, `lang.text("\\(n) responses")`), the
compiler lists them, and this tool keeps the catalog in step.

  tools/strings.py check          every check below; exit 0 and STRINGS PASS when all pass
  tools/strings.py sync           add the new sentences of the code to the catalog, mark the gone ones
  tools/strings.py missing        the sentences that have no French yet
  tools/strings.py set KEY FR     write the French of a sentence (plural: --one TEXT --other TEXT)
  tools/strings.py rename LANG OLD NEW
                                  change a word in every sentence of one language (en or fr),
                                  e.g. `rename en Response Reply` (whole words, capitalized or not)
  tools/strings.py shown DIR      compare the texts of the French and English snapshots in DIR

`check` (also run by tools/selftest.sh):
  1. every sentence of the code is in the catalog, and the catalog has none the code no longer uses;
  2. every sentence has its French, plural forms included, with the same holes as the English;
  3. no em dash, no en dash, no hyphen between spaces, in either language;
  4. no text written in the code without going through the catalog (a literal that looks like
     words and is not a sentence of the catalog), except the lines of Localization/not-text.txt.

LOT=<name> uses that lot's build folder for the compiler's list.
"""
import glob
import json
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, "Localization", "Localizable.xcstrings")
NOT_TEXT = os.path.join(ROOT, "Localization", "not-text.txt")
LOT = os.environ.get("LOT", "")
DEV = os.path.expanduser("~/Library/Developer/TokenMeter")
SCRATCH = os.path.join(DEV, "strings-build" + (f"-{LOT}" if LOT else ""))
STRINGSDATA = os.path.join(DEV, "strings" + (f"-{LOT}" if LOT else ""))
LANGS = ["en", "fr"]
# Files whose literals are never shown in the app: printed test output, SQL.
NEVER_SHOWN = {"SelfTest.swift", "SelfTest+Settings.swift", "SelfTest+Agents.swift", "SelfTest+Speed.swift", "SelfTest+Updates.swift", "SelfTest+Origin.swift", "SelfTest+FirstLaunch.swift", "Snapshot.swift", "Snapshot+FirstLaunch.swift", "Database.swift", "Backups.swift"}

PLACEHOLDER = re.compile(r"%(?:(\d+)\$)?(?:#@\w+@|lld|ld|d|@|f|\.\d+f|u|llu)")
DASHES = re.compile(r"[\u2014\u2013]|\s-\s")


def load():
    with open(CATALOG, encoding="utf-8") as f:
        return json.load(f)


def save(catalog):
    # The layout Xcode writes, so a later edit in Xcode changes only what it must.
    text = json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True, separators=(",", " : "))
    with open(CATALOG, "w", encoding="utf-8") as f:
        f.write(text + "\n")


def extract(quiet=False):
    """Builds the package with the compiler's list of sentences (one .stringsdata per file)."""
    os.makedirs(STRINGSDATA, exist_ok=True)
    for old in glob.glob(os.path.join(STRINGSDATA, "*.stringsdata")):
        os.remove(old)
    cmd = ["swift", "build", "--package-path", ROOT, "--scratch-path", SCRATCH,
           "-Xswiftc", "-emit-localized-strings", "-Xswiftc", "-emit-localized-strings-path", "-Xswiftc", STRINGSDATA]
    # Every file must be compiled again for its list to be written: start
    # from an empty build folder (the package has no dependency to fetch).
    subprocess.run(["rm", "-rf", SCRATCH])
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        print(result.stdout[-3000:], result.stderr[-3000:])
        sys.exit("STRINGS FAIL the build failed")
    files = glob.glob(os.path.join(STRINGSDATA, "*.stringsdata"))
    if not quiet:
        print(f"{len(files)} files listed")
    return files


def used_keys(files):
    """{key: [(file, line)]} of every sentence the code sends to the catalog."""
    keys = {}
    for path in files:
        with open(path, encoding="utf-8") as f:
            data = json.load(f)
        source = os.path.basename(data["source"])
        for table, entries in data["tables"].items():
            for entry in entries:
                keys.setdefault(entry["key"], []).append((source, entry["location"]["startingLine"]))
    return keys


def units(entry, lang):
    """Every text of a language in an entry: the plain value, or each plural form."""
    loc = entry.get("localizations", {}).get(lang)
    if not loc:
        return []
    out = []
    if "stringUnit" in loc:
        out.append(loc["stringUnit"])
    for forms in loc.get("variations", {}).get("plural", {}).values():
        out.append(forms["stringUnit"])
    for sub in loc.get("substitutions", {}).values():
        for forms in sub.get("variations", {}).get("plural", {}).values():
            out.append(forms["stringUnit"])
    return out


def texts(key, entry, lang):
    found = [unit["value"] for unit in units(entry, lang)]
    if lang == "en" and not found:
        return [key]
    return found


def holes(text):
    """The kinds of holes of a sentence, in argument order: ['@', 'lld']."""
    out = {}
    position = 0
    for match in PLACEHOLDER.finditer(text):
        spec = match.group(0)
        if "#@" in spec:
            continue
        position += 1
        number = int(match.group(1)) if match.group(1) else position
        kind = re.sub(r"^%(\d+\$)?", "", spec)
        out[number] = "lld" if kind in ("lld", "ld", "d", "llu", "u") else kind
    return out


def sentence_holes(key, entry, lang):
    """The holes of a language's sentence, substitutions included."""
    loc = entry.get("localizations", {}).get(lang, {})
    result = {}
    for text in texts(key, entry, lang):
        result.update(holes(text))
    for sub in loc.get("substitutions", {}).values():
        result[sub["argNum"]] = "lld" if sub.get("formatSpecifier") in ("lld", "ld", "d") else sub.get("formatSpecifier")
    return result


def hard_coded(localized_lines):
    """Literals of the code that look like words and never reach the catalog."""
    allowed = set()
    if os.path.exists(NOT_TEXT):
        with open(NOT_TEXT, encoding="utf-8") as f:
            for line in f:
                line = line.rstrip("\n")
                if not line.strip() or line.startswith("#"):
                    continue
                parts = [p.strip() for p in line.split("|")]
                if len(parts) >= 2:
                    allowed.add((parts[0], parts[1]))
    sources = [p for p in glob.glob(os.path.join(ROOT, "Sources", "**", "*.swift"), recursive=True)
               if os.path.basename(p) not in NEVER_SHOWN]
    with tempfile.TemporaryDirectory() as out:
        subprocess.run(["xcrun", "xcstringstool", "extract", "--all-potential-swift-keys", *sources, "-o", out],
                       check=True, capture_output=True)
        found = []
        for path in glob.glob(os.path.join(out, "*.stringsdata")):
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            source = os.path.basename(data["source"])
            for entry in data["tables"].get("__PotentialKeys", []):
                literal = entry["key"]
                line = entry["location"]["startingLine"]
                if (source, line, bare(literal)) in localized_lines or (source, literal) in allowed:
                    continue
                if is_comment(data["source"], line, literal):
                    continue
                if looks_like_words(literal):
                    found.append((source, line, literal))
    # Text(verbatim:) never goes to the catalog: a sentence there is written in the code.
    for path in sources:
        source = os.path.basename(path)
        with open(path, encoding="utf-8") as f:
            for number, text in enumerate(f, 1):
                for match in re.finditer(r'verbatim:\s*"((?:[^"\\]|\\.)*)"', text):
                    literal = match.group(1)
                    if (source, literal) not in allowed and looks_like_words(literal):
                        found.append((source, number, literal))
    return sorted(found)


def is_comment(path, line, literal):
    """The `comment:` of a sentence sent to the catalog: a note for translators, never shown."""
    try:
        with open(path, encoding="utf-8") as f:
            text = f.read().splitlines()[line - 1]
    except (OSError, IndexError):
        return False
    start = text.find('"' + literal.replace("%arg", "")[:20])
    return start >= 0 and text[:start].rstrip().endswith("comment:")


def bare(text):
    """A sentence without its holes ("%@", "%lld", "%arg"), to match a literal with its catalog key."""
    return re.sub(r"%(?:arg|\d+\$)?[#@\w.]*", "", text).strip()


def looks_like_words(literal):
    text = literal.replace("%arg", "")
    if not re.search(r"[A-Za-zÀ-ÖØ-öø-ÿ]", text):
        return False
    if re.search(r"[À-ÖØ-öø-ÿ’]", text):   # accents: French words (not × or ÷)
        return True
    if re.search(r"[_\\{}=;]|\.[a-z]", text):
        return False                          # code, a file name, a key path
    if re.search(r"%arg ?[A-Za-z]{2,}|[A-Za-z]{2,} ?%arg", literal):
        return True                           # a number glued to a word: "\(n) tokens"
    if re.match(r" +[A-Za-z]{2,}", literal):
        return True                           # the end of a sentence: x + " sessions"
    if re.search(r"[a-z] +[A-Za-z]|[A-Za-z] +[a-z]", text):
        return True                           # two words with a space, even with a slash
    return bool(re.fullmatch(r"[A-Z][a-z]+[.!?]?", text.strip()))  # one capitalized word


def check():
    files = extract()
    used = used_keys(files)
    catalog = load()
    strings = catalog["strings"]
    problems = []

    for key in sorted(used):
        if key not in strings:
            where = ", ".join(f"{f}:{l}" for f, l in used[key][:2])
            problems.append(f"not in the catalog ({where}): {key!r}  -> tools/strings.py sync")
    for key, entry in sorted(strings.items()):
        if key not in used and entry.get("extractionState") != "manual":
            problems.append(f"no longer used by the code: {key!r}  -> tools/strings.py sync")

    for key, entry in sorted(strings.items()):
        if entry.get("shouldTranslate") is False:
            continue
        fr = units(entry, "fr")
        if not fr:
            problems.append(f"no French: {key!r}  -> tools/strings.py set")
            continue
        if any(unit.get("state") != "translated" or not unit.get("value") for unit in fr):
            problems.append(f"French to review: {key!r}")
        en_holes, fr_holes = sentence_holes(key, entry, "en"), sentence_holes(key, entry, "fr")
        if sorted(en_holes.items()) != sorted(fr_holes.items()):
            problems.append(f"the holes differ between English {en_holes} and French {fr_holes}: {key!r}")
        for lang in LANGS:
            for text in texts(key, entry, lang):
                if DASHES.search(text):
                    problems.append(f"a dash in the {lang} text {text!r}: use a comma, a colon, parentheses or a period")

    # A sentence sent to the catalog is skipped where it is, not the whole line around it.
    localized_lines = {(f, l, bare(key)) for key, places in used.items() for f, l in places}
    for source, line, literal in hard_coded(localized_lines):
        problems.append(f"written in the code, not in the catalog: {source}:{line} {literal!r}"
                        "  -> String(localized:) or Text(\"…\"), or a line in Localization/not-text.txt")

    for problem in problems:
        print("FAIL", problem)
    if problems:
        print(f"STRINGS FAIL {len(problems)} problems")
        return 1
    print(f"STRINGS PASS {len(strings)} sentences in English and French, {len(used)} used by the code, no text written in the code")
    return 0


def sync():
    files = extract()
    subprocess.run(["xcrun", "xcstringstool", "sync", CATALOG, "--stringsdata", *files], check=True)
    catalog = load()
    save(catalog)
    missing()


def missing():
    catalog = load()
    count = 0
    for key, entry in sorted(catalog["strings"].items()):
        if entry.get("shouldTranslate") is False:
            continue
        if not units(entry, "fr"):
            count += 1
            print("no French:", repr(key))
        elif entry.get("extractionState") == "stale":
            print("stale (no longer in the code):", repr(key))
    print(f"{count} sentences without French")


def set_french(args):
    if not args:
        sys.exit("usage: tools/strings.py set KEY FRENCH | set KEY --one TEXT --other TEXT")
    key = args[0]
    catalog = load()
    entry = catalog["strings"].setdefault(key, {})
    loc = entry.setdefault("localizations", {})
    if "--one" in args and "--other" in args:
        one = args[args.index("--one") + 1]
        other = args[args.index("--other") + 1]
        loc["fr"] = {"variations": {"plural": {
            "one": {"stringUnit": {"state": "translated", "value": one}},
            "other": {"stringUnit": {"state": "translated", "value": other}}}}}
    else:
        loc["fr"] = {"stringUnit": {"state": "translated", "value": args[1]}}
    save(catalog)
    print("set", repr(key))


def rename(lang, old, new):
    """Replaces a whole word in every text of one language, keeping its capital."""
    catalog = load()
    pattern = re.compile(r"\b(" + re.escape(old) + r")\b", re.IGNORECASE)

    def replace(match):
        word = match.group(1)
        if word.isupper() and len(word) > 1:
            return new.upper()
        if word[0].isupper():
            return new[0].upper() + new[1:]
        return new[0].lower() + new[1:]

    changed = 0
    for key, entry in catalog["strings"].items():
        if lang == "en" and not units(entry, "en"):
            # The English text is the key: write it out before changing it.
            if pattern.search(key):
                entry.setdefault("localizations", {})["en"] = {"stringUnit": {"state": "translated", "value": key}}
        for unit in units(entry, lang):
            value = pattern.sub(replace, unit["value"])
            if value != unit["value"]:
                unit["value"] = value
                changed += 1
    save(catalog)
    print(f"{changed} texts changed in {lang}. Rebuild the app, then look at the snapshots: a longer word can cut a line.")


def shown(directory):
    """Texts on screen that are the same in the French and English snapshots: a text the
    catalog does not translate, unless it is data (names, numbers) or a word both languages share."""
    catalog = load()
    shared = set()
    for key, entry in catalog["strings"].items():
        en = " ".join(texts(key, entry, "en"))
        fr = " ".join(texts(key, entry, "fr"))
        shared |= set(re.findall(r"[A-Za-zÀ-ÿ]{2,}", en)) & set(re.findall(r"[A-Za-zÀ-ÿ]{2,}", fr))
    data_words = set()
    data_file = os.path.join(directory, "data-words.json")
    if os.path.exists(data_file):
        with open(data_file, encoding="utf-8") as f:
            data_words = set(json.load(f))
    problems = 0
    fr_dir, en_dir = os.path.join(directory, "fr_FR"), os.path.join(directory, "en_US")
    for fr_path in sorted(glob.glob(os.path.join(fr_dir, "*-texts.json"))):
        en_path = os.path.join(en_dir, os.path.basename(fr_path))
        if not os.path.exists(en_path):
            continue
        with open(fr_path, encoding="utf-8") as f:
            fr_texts = set(json.load(f))
        with open(en_path, encoding="utf-8") as f:
            en_texts = set(json.load(f))
        for text in sorted(fr_texts & en_texts):
            # The start of a session's id (the panel that explains an amount) is data.
            text = re.sub(r"\bsession \w{8}\b", "session", text)
            # Read back from the pictures: a few letters alone are marks of a chart read as text.
            if len(re.findall(r"[A-Za-zÀ-ÿ]", text)) < 4:
                continue
            # A whole path (Réglages > Agents shows the folders read) is data, never words.
            if re.fullmatch(r"~?/\S.*", text) and " " not in text.split("/")[0]:
                continue
            words = set(re.findall(r"[A-Za-zÀ-ÿ]{2,}", text))
            # A path cut in its middle ("/User...lients") leaves pieces of data words.
            # Vision reads the ellipsis as "...", "\u2026" or a single dot.
            # The cut can fall next to a slash too ("/Users/demo/...ments/Clients").
            cut = "\u2026" in text or re.search(r"[A-Za-z/]\.{1,3}[A-Za-z/]", text) is not None
            strange = sorted(w for w in words if w not in shared and w not in data_words
                             and not (cut and any(w in d for d in data_words)))
            if strange:
                problems += 1
                print(f"SAME IN BOTH {os.path.basename(fr_path)}: {text!r} ({', '.join(strange)})")
    print("SHOWN PASS" if problems == 0 else f"SHOWN FAIL {problems} texts")
    return 1 if problems else 0


def main():
    args = sys.argv[1:]
    if not args or args[0] in ("-h", "--help"):
        print(__doc__)
        return 0
    command = args[0]
    if command == "check":
        return check()
    if command == "sync":
        sync()
        return 0
    if command == "missing":
        missing()
        return 0
    if command == "set":
        set_french(args[1:])
        return 0
    if command == "rename" and len(args) == 4 and args[1] in LANGS:
        rename(args[1], args[2], args[3])
        return 0
    if command == "shown" and len(args) == 2:
        return shown(args[1])
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
