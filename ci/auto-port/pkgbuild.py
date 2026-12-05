"""Derive the PKGBUILD of an auto-port from main's PKGBUILD and the ported patches.

The porter (Claude) never edits the PKGBUILD. This script, run from a trusted checkout by
the publish job and again by the gate (which compares byte for byte), makes the only
changes an auto-port may make to it:

  - the pin moves to the upstream release the series was ported to (ci/pin.sh stable:
    _tag, _commit, pkgver), so pull request checks test that release;
  - a patch the port dropped (upstream contains it) leaves source=(), sha256sums=() and
    prepare();
  - sha256sums=() is recomputed from the files.

pkgrel stays: the failed upstream version was never released, and the other channel's
release is not rebuilt by a patch change.

Usage: python3 -I ci/auto-port/pkgbuild.py <base dir> <patch dir> <tag> <commit> <pkgver>
  <base dir>   trusted checkout (PKGBUILD, BambuStudio.desktop, ci/pin.sh)
  <patch dir>  directory with the ported NNNN-*.patch files (a subset of the base series)
Prints the new PKGBUILD.
"""

import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

PATCH = re.compile(r"[0-9]{4}-[A-Za-z0-9._-]{1,80}\.patch")


def fail(msg):
    sys.exit(f"pkgbuild.py: {msg}")


def series(base):
    out = subprocess.run(
        ["bash", str(base / "ci/port/series.sh"), str(base)],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    return out.split()


def pin(base, tag, commit, pkgver):
    with tempfile.TemporaryDirectory() as tmp:
        shutil.copy(base / "PKGBUILD", Path(tmp, "PKGBUILD"))
        subprocess.run(
            ["bash", str(base / "ci/pin.sh"), "stable", tag, commit, pkgver],
            cwd=tmp,
            check=True,
        )
        return Path(tmp, "PKGBUILD").read_text(encoding="utf-8")


def drop(text, name):
    lines = text.split("\n")
    out = []
    for line in lines:
        if line == f"\t'{name}'":
            continue  # source=() entry
        if re.fullmatch(rf'\s*patch -Np1 < "\$srcdir"/{re.escape(name)}', line):
            continue  # a single patch line in prepare()
        m = re.fullmatch(r"(\s*for p in )(.*)(; do)", line)
        if m and name in m.group(2).split():
            rest = [p for p in m.group(2).split() if p != name]
            if not rest:
                fail(f"dropping {name} empties the for loop in prepare()")
            line = m.group(1) + " ".join(rest) + m.group(3)
        out.append(line)
    text = "\n".join(out)
    for line in text.split("\n"):
        if name in line and not line.lstrip().startswith("#"):
            fail(f"{name} is still used in the PKGBUILD: {line.strip()}")
    return text


def sums(text, files):
    m = re.search(r"^source=\(\n(.*?)\n\)$", text, re.M | re.S)
    if not m:
        fail("no source=( ... ) block")
    values = []
    for entry in m.group(1).split("\n"):
        e = re.fullmatch(r"\t(['\"])(.+)\1", entry)
        if not e:
            fail(f"unexpected source line: {entry!r}")
        src = e.group(2)
        if "::git+" in src or src.startswith("git+"):
            values.append("SKIP")
        elif src in files:
            values.append(hashlib.sha256(files[src].read_bytes()).hexdigest())
        else:
            fail(f"source {src} not found")
    block = "sha256sums=(" + "\n            ".join(f"'{v}'" for v in values) + ")"
    new, n = re.subn(r"^sha256sums=\((?:[^()]*)\)$", block, text, count=1, flags=re.M)
    if n != 1:
        fail("no sha256sums=( ... ) block")
    return new


def main():
    base, patches = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
    tag, commit, pkgver = sys.argv[3:6]
    old = series(base)
    have = sorted(p.name for p in patches.iterdir())
    for name in have:
        p = patches / name
        if not PATCH.fullmatch(name) or p.is_symlink() or not p.is_file():
            fail(f"unexpected entry in the patch directory: {name!r}")
        if name not in old:
            fail(f"{name} is not a patch of the series on main")
    if not have:
        fail("no patches left")
    text = pin(base, tag, commit, pkgver)
    for name in old:
        if name not in have:
            text = drop(text, name)
    files = {"BambuStudio.desktop": base / "BambuStudio.desktop"}
    files.update({n: patches / n for n in have})
    sys.stdout.write(sums(text, files))


main()
