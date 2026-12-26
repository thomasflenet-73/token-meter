#!/usr/bin/env python3
"""Looks for personal traces in the repository and in the built app.

    python3 tools/traces.py                 the repo, its git history, and ~/Applications/Token Meter.app
    python3 tools/traces.py <path.app>      another built app (a lot, a release)
    python3 tools/traces.py --repo-only     the repo and its history, no app

A trace is anything that tells who made the app or on which Mac: a word of
the private list, an e-mail address, or a home folder (/Users/<account>)
other than the fake one of the test logs. The app is searched byte by byte,
the program included: a build can keep the folders it was made in.

The private list is itself a trace, so it never enters this repo. It is read
from $TRACES_FILE, or by default from ../Compteur/docs/traces-interdites.txt
next to this repo. One trace per line, case ignored, # starts a comment. A
word made of letters and digits only must match as a whole word.

Exit 0: no trace. Exit 1: traces found (each one printed with its place).
Exit 2: the list is missing.

Python 3.9, standard library only.
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
DEFAULT_LIST = os.path.join(os.path.dirname(REPO), "Compteur", "docs", "traces-interdites.txt")
DEFAULT_APP = os.path.expanduser("~/Applications/Token Meter.app")

# The fake home folder of the test logs, and macOS's shared one.
ALLOWED_HOMES = {b"demo", b"shared"}
# The only addresses allowed, and only in the git history (authors and the
# Co-Authored-By line), never in a file. Put together here, so this file
# holds no address itself.
ALLOWED_GIT_EMAILS = {b"noreply" + b"@" + domain for domain in (b"token-meter.invalid", b"anthropic.com")}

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


def is_email(match):
    """Not an e-mail: an image name like icon@2x.png, or a Swift attribute."""
    text = match.lower()
    return not re.search(rb"@\d+x\.", text)


def scan(data, words, place, found, allowed_emails=frozenset()):
    for name, pattern in words:
        for m in pattern.finditer(data):
            found.append((place, "word « %s »" % name, context(data, m.start(), m.end())))
    for m in EMAIL.finditer(data):
        if is_email(m.group(0)) and m.group(0).lower() not in allowed_emails:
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
    # The history: authors, committers and messages of every commit.
    log = subprocess.run(["git", "-C", REPO, "log", "--all", "--format=%an <%ae>%n%cn <%ce>%n%B%n----"],
                         capture_output=True).stdout
    scan(log, words, "git history", found, ALLOWED_GIT_EMAILS)
    # The local identity of this repo.
    for key in ("user.name", "user.email"):
        value = subprocess.run(["git", "-C", REPO, "config", "--local", key], capture_output=True).stdout
        scan(value, words, "git config " + key, found, ALLOWED_GIT_EMAILS)
    return len(files)


def scan_app(app, words, found):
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
    files = scan_repo(words, found)
    print("TRACES repo: %d files and the git history, %d words of the list" % (files, len(words)))
    if "--repo-only" not in args:
        apps = [a for a in args if not a.startswith("--")] or [DEFAULT_APP]
        for app in apps:
            if not os.path.isdir(app):
                print("TRACES no app at %s: build it first (./build.sh)" % app)
                return 1
            count = scan_app(app, words, found)
            print("TRACES app: %s, %d files, the program included" % (app, count))
    for place, kind, piece in found:
        print("TRACE %s: %s: %s" % (place, kind, piece))
    print("TRACES PASS no trace" if not found else "TRACES FAIL %d traces" % len(found))
    return 0 if not found else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
