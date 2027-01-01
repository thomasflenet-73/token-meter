#!/usr/bin/env python3
"""Makes the Homebrew package of a built app, and its formula.

    python3 tools/package.py --app "<folder>/Token Meter.app" --account <name> --out <folder>
                             [--base-url <address of the two archives>]

tools/release.sh calls it. Nothing is sent anywhere. In <out>:

    token-meter-<version>.all.bottle.tar.gz   what Homebrew installs: already built, so the person
                                              needs no developer tools
    token-meter-<version>.tar.gz              the same files, for a Homebrew that wants no bottle
    token-meter.rb                            the formula, for Formula/ in the homebrew-apps repository

A formula and not a cask: macOS refuses an app without a certificate when it
comes from a cask (quarantine). The app travels in libexec/Token Meter, without
".app": macOS would otherwise show it twice, in Homebrew's folder and in the
Applications folder. Bundle/token-meter puts it in place under its real name.

The archives name no owner and keep the date of the app's build, not of each file.

Python 3.9, standard library only.
"""
import argparse
import gzip
import hashlib
import io
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tarfile
import tempfile

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

FORMULA = '''class TokenMeter < Formula
  desc "Shows what your coding agents use, and what it would cost at API prices"
  homepage "https://github.com/{account}/token-meter"
  url "{base}/token-meter-{version}.tar.gz"
  version "{version}"
  sha256 "{source_sha}"
  license "MIT"
{bottle}
  depends_on arch: :arm64
  depends_on macos: :tahoe

  def install
    bin.install "bin/token-meter"
    libexec.install "libexec/Token Meter"
  end

  def caveats
    <<~EOS
      To put Token Meter in your Applications folder and open it:
        token-meter
      To remove it, before "brew uninstall token-meter":
        token-meter uninstall
      The guide, also for a coding agent that installs it for someone:
        https://github.com/{account}/token-meter/blob/main/INSTALL.md
    EOS
  end

  test do
    assert_match "token-meter uninstall", shell_output("#{{bin}}/token-meter help")
  end
end
'''

BOTTLE = '''
  bottle do
    root_url "{base}"
    sha256 cellar: :any_skip_relocation, all: "{bottle_sha}"
  end
'''


def archive(folder, name, out, date):
    """<folder> as <name>/ in a .tar.gz: no owner, no name of account, one date."""
    def clean(info):
        info.uid = info.gid = 0
        info.uname = info.gname = ""
        info.mtime = date
        info.mode = 0o755 if info.isdir() or info.mode & 0o100 else 0o644
        return info
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.PAX_FORMAT) as tar:
        tar.add(folder, name, filter=clean)   # sorted by tarfile: the same files make the same archive
    with open(out, "wb") as f, gzip.GzipFile(filename="", mode="wb", fileobj=f, mtime=date) as packed:
        packed.write(raw.getvalue())
    with open(out, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description="Makes the Homebrew package and its formula.")
    parser.add_argument("--app", required=True)
    parser.add_argument("--account", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--base-url")
    args = parser.parse_args()

    info_file = os.path.join(args.app, "Contents", "Info.plist")
    with open(info_file, "rb") as f:
        version = plistlib.load(f)["CFBundleShortVersionString"]
    date = int(os.path.getmtime(info_file))
    base = args.base_url or "https://github.com/%s/token-meter/releases/download/v%s" % (args.account, version)
    os.makedirs(args.out, exist_ok=True)

    with tempfile.TemporaryDirectory() as work:
        keg = os.path.join(work, "keg")
        os.makedirs(os.path.join(keg, "bin"))
        os.makedirs(os.path.join(keg, "libexec"))
        shutil.copyfile(os.path.join(REPO, "Bundle", "token-meter"), os.path.join(keg, "bin", "token-meter"))
        os.chmod(os.path.join(keg, "bin", "token-meter"), 0o755)
        shutil.copyfile(os.path.join(REPO, "LICENSE"), os.path.join(keg, "LICENSE"))
        packed = os.path.join(keg, "libexec", "Token Meter")
        subprocess.run(["/usr/bin/ditto", "--noextattr", "--noqtn", args.app, packed], check=True)
        subprocess.run(["/usr/bin/codesign", "--verify", "--strict", packed], check=True)

        source_sha = archive(keg, "token-meter-" + version, os.path.join(args.out, "token-meter-%s.tar.gz" % version), date)
        fields = {"account": args.account, "base": base, "version": version, "source_sha": source_sha}
        # What Homebrew adds to a package it builds itself: the formula, and how it was built.
        os.makedirs(os.path.join(keg, ".brew"))
        with open(os.path.join(keg, ".brew", "token-meter.rb"), "w", encoding="utf-8") as f:
            f.write(FORMULA.format(bottle="", **fields))
        with open(os.path.join(keg, "INSTALL_RECEIPT.json"), "w", encoding="utf-8") as f:
            json.dump({"homebrew_version": "7.0.19", "built_as_bottle": True, "poured_from_bottle": False,
                       "changed_files": [], "source_modified_time": date, "compiler": "clang", "runtime_dependencies": [],
                       "source": {"tap": args.account + "/apps", "spec": "stable", "versions": {"stable": version}}}, f, indent=2)
        cellar = os.path.join(work, "cellar")
        os.makedirs(cellar)
        os.rename(keg, os.path.join(cellar, version))
        bottle_sha = archive(cellar, "token-meter", os.path.join(args.out, "token-meter-%s.all.bottle.tar.gz" % version), date)

    with open(os.path.join(args.out, "token-meter.rb"), "w", encoding="utf-8") as f:
        f.write(FORMULA.format(bottle=BOTTLE.format(base=base, bottle_sha=bottle_sha), **fields))
    return 0


if __name__ == "__main__":
    sys.exit(main())
