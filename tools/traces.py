#!/usr/bin/env python3
"""Looks for personal traces in the repository and in the built app.

    python3 tools/traces.py                 the repo, its git history, and ~/Applications/Token Meter.app
                                            (with LOT=<name>: the lot's app instead)
    python3 tools/traces.py <path.app>      another built app (a lot, a release), or any folder
    python3 tools/traces.py <file.tar.gz>   a package: its content and the owner written on each file
    python3 tools/traces.py --repo-only     the repo and its history, no app

A trace is anything that tells who made the app or on which Mac: a word of
the private list, an e-mail address, or a home folder (/Users/<account>)
other than the fake one of the test logs. One exception: the exact name of the
GitHub account the versions are published from (ReleaseSource.account). The app is searched byte by byte,
the program included: a build can keep the folders it was made in.

The private list is itself a trace, so it never enters this repo. It is read
from $TRACES_FILE, or by default from ../Compteur/docs/traces-interdites.txt
next to this repo. One trace per line, case ignored, # starts a comment. A
word made of letters and digits only must match as a whole word.

Exit 0: no trace. Exit 1: traces found (each one printed with its place).
Exit 2: the list is missing.

Python 3.9, standard library only.
"""
import gzip
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
DEFAULT_LIST = os.path.join(os.path.dirname(REPO), "Compteur", "docs", "traces-interdites.txt")
# The app build.sh installs: the lot's copy when LOT is set, as in build.sh.
DEFAULT_APP = (os.path.expanduser("~/Library/Developer/TokenMeter/lots/%s/Token Meter.app" % os.environ["LOT"])
               if os.environ.get("LOT") else os.path.expanduser("~/Applications/Token Meter.app"))

# The fake home folder of the test logs, and macOS's shared one.
ALLOWED_HOMES = {b"demo", b"shared"}
# The only addresses allowed, and only in the git history (authors and the
# Co-Authored-By line), never in a file. Put together here, so this file
# holds no address itself.
ALLOWED_GIT_EMAILS = {b"noreply" + b"@" + domain for domain in (b"token-meter.invalid", b"anthropic.com")}

# The GitHub account of the releases (ReleaseSource.account) is public: its
# exact name is not a trace, even when it holds a word of the list. Nothing
# looser: the same word alone, in capitals or in a longer name still is one.
# The anonymous address GitHub gives it is allowed too, in the history only.
RELEASE_SOURCE = os.path.join(REPO, "Sources", "TokenMeterKit", "ReleaseChecker.swift")

EMAIL = re.compile(rb"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}")
HOME = re.compile(rb"/Users/([A-Za-z0-9._-]+)")
# Fixture folders encode /Users/<account> as -Users-<account>-.
ENCODED_HOME = re.compile(rb"-Users-([A-Za-z0-9._]+)-")


def load_list(path):
    words = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            escaped = re.escape(line.encode("utf-8"))
            if re.fullmatch(r"[A-Za-z0-9]+", line):
                escaped = rb"(?<![A-Za-z0-9])" + escaped + rb"(?![A-Za-z0-9])"
            words.append((line, re.compile(escaped, re.IGNORECASE)))
    return words


def release_account():
    """The GitHub account of the releases, None until it is chosen."""
    with open(RELEASE_SOURCE, encoding="utf-8") as f:
        m = re.search(r'static let account: String\? = "([A-Za-z0-9-]+)"', f.read())
    return m.group(1) if m else None


def account_places(data):
    """Where the exact name of the account is written."""
    account = release_account()
    if not account:
        return []
    exact = rb"(?<![A-Za-z0-9._-])" + re.escape(account.encode()) + rb"(?![A-Za-z0-9_+\xc3-]|\.[A-Za-z0-9])"   # \xc3: an accented letter
    return [m.span() for m in re.finditer(exact, data)]


def is_allowed_address(address, allowed):
    if address in allowed:
        return True
    account = release_account() if allowed else None
    return bool(account and re.fullmatch(rb"(\d+\+)?" + account.lower().encode() + rb"@users\.noreply\.github\.com", address))


def is_email(match):
    """Not an e-mail: an image name like icon@2x.png, or a Swift attribute."""
    text = match.lower()
    return not re.search(rb"@\d+x\.", text)


def scan(data, words, place, found, allowed_emails=frozenset()):
    public = None   # looked up at the first word found: most files hold none
    for name, pattern in words:
        for m in pattern.finditer(data):
            if public is None:
                public = account_places(data)
            if any(start <= m.start() and m.end() <= end for start, end in public):
                continue
            found.append((place, "word « %s »" % name, context(data, m.start(), m.end())))
    for m in EMAIL.finditer(data):
        if is_email(m.group(0)) and not is_allowed_address(m.group(0).lower(), allowed_emails):
            found.append((place, "e-mail address", context(data, m.start(), m.end())))
    for pattern in (HOME, ENCODED_HOME):
        for m in pattern.finditer(data):
            if m.group(1).lower() not in ALLOWED_HOMES:
                found.append((place, "home folder", context(data, m.start(), m.end())))


def context(data, start, end):
    """A short, printable piece around the match."""
    piece = data[max(0, start - 20):end + 20]
    text = piece.decode("utf-8", "replace")
    return "".join(c if c.isprintable() else "·" for c in text)


def repo_files():
    out = subprocess.run(["git", "-C", REPO, "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                         capture_output=True, check=True).stdout
    return [p for p in out.decode("utf-8").split("\0") if p]


def scan_repo(words, found):
    files = repo_files()
    for rel in files:
        path = os.path.join(REPO, rel)
        # The name of a file is a trace too.
        scan(rel.encode("utf-8"), words, "file name: " + rel, found)
        if os.path.isfile(path):
            with open(path, "rb") as f:
                scan(f.read(), words, rel, found)
    # The history: every object reachable from a branch or a tag, so a file
    # committed then removed is still searched. Commits hold the authors,
    # committers and messages (the only place the allowed addresses may be);
    # blobs hold every version of every file; trees hold the file names.
    objects = scan_history(words, found)
    # The local identity of this repo.
    for key in ("user.name", "user.email"):
        value = subprocess.run(["git", "-C", REPO, "config", "--local", key], capture_output=True).stdout
        scan(value, words, "git config " + key, found, ALLOWED_GIT_EMAILS)
    return len(files), objects


def scan_history(words, found):
    listing = subprocess.run(["git", "-C", REPO, "rev-list", "--all", "--objects"],
                             capture_output=True, check=True).stdout
    shas = b"\n".join(line.split(b" ", 1)[0] for line in listing.splitlines() if line)
    if not shas:
        return 0
    data = subprocess.run(["git", "-C", REPO, "cat-file", "--batch"], input=shas + b"\n",
                          capture_output=True, check=True).stdout
    count, at = 0, 0
    while at < len(data):
        end = data.index(b"\n", at)
        sha, kind, size = data[at:end].split(b" ")
        body = data[end + 1:end + 1 + int(size)]
        at = end + 1 + int(size) + 1
        place = "git history (%s %s)" % (kind.decode(), sha[:10].decode())
        if kind == b"tree":
            # Entries are "<mode> <name>\0<20-byte id>": search the names only.
            body = b"\n".join(re.findall(rb"\d+ ([^\0]*)\0", body))
        allowed = ALLOWED_GIT_EMAILS if kind in (b"commit", b"tag") else frozenset()
        scan(body, words, place, found, allowed)
        count += 1
    return count


def scan_app(app, words, found):
    if os.path.isfile(app):
        # The whole archive, uncompressed: the files, their names, and the owner of each.
        with gzip.open(app) as f:
            scan(f.read(), words, os.path.basename(app), found)
        return 1
    count = 0
    for root, _, names in os.walk(app):
        for name in names:
            path = os.path.join(root, name)
            rel = os.path.relpath(path, os.path.dirname(app))
            scan(rel.encode("utf-8"), words, "file name: " + rel, found)
            if os.path.isfile(path) and not os.path.islink(path):
                with open(path, "rb") as f:
                    scan(f.read(), words, rel, found)
                count += 1
    return count


def main(args):
    list_path = os.environ.get("TRACES_FILE") or DEFAULT_LIST
    if not os.path.isfile(list_path):
        print("TRACES no list: put it at %s or set TRACES_FILE" % list_path)
        return 2
    words = load_list(list_path)
    found = []
    files, objects = scan_repo(words, found)
    print("TRACES repo: %d files, %d git objects of the history, %d words of the list" % (files, objects, len(words)))
    if "--repo-only" not in args:
        apps = [a for a in args if not a.startswith("--")] or [DEFAULT_APP]
        for app in apps:
            if not os.path.exists(app):
                print("TRACES no app at %s: build it first (./build.sh)" % app)
                return 1
            count = scan_app(app, words, found)
            print("TRACES %s: %s, %d files, the program included" % ("package" if os.path.isfile(app) else "app", app, count))
    for place, kind, piece in found:
        print("TRACE %s: %s: %s" % (place, kind, piece))
    print("TRACES PASS no trace" if not found else "TRACES FAIL %d traces" % len(found))
    return 0 if not found else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
