"""Tests for the series scripts (rebase-series.sh, export-series.sh) and
ci/auto-port/pkgbuild.py, on a tiny upstream.

Why: an auto-port lands without a human. Export must keep a patch file byte for byte when
the port did not change it (no churn, the reviewer sees only real changes), keep a patch's
free-text preamble when it rewrites the diff, and drop a patch that upstream merged, and
the PKGBUILD that the gate re-derives must follow exactly: pin moved, the dropped patch
gone from source=(), sha256sums=() and prepare(), nothing else touched.

Run: python3 -m pytest -q -p no:cacheprovider ci/port
"""

import hashlib
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
PORT = ROOT / "ci/port"

PKGBUILD = """_tag=v01.00.00.01
_commit=%s

pkgname=bambu-studio
pkgver=1.0.0.1.r0.g%s
pkgrel=3
source=(
\t"BambuStudio::git+https://github.com/bambulab/BambuStudio.git#commit=$_commit"
\t'BambuStudio.desktop'
\t'0001-plain-diff.patch'
\t'0002-merged-upstream.patch'
\t'0003-conflicts.patch'
)
sha256sums=('SKIP'
            'x'
            'x'
            'x'
            'x')

prepare() {
\tcd "$srcdir/BambuStudio"
\t# 0002 is applied first on purpose: prepare() order, not file name order.
\tpatch -Np1 < "$srcdir"/0002-merged-upstream.patch
\tlocal p
\tfor p in 0001-plain-diff.patch 0003-conflicts.patch; do
\t\tpatch -Np1 < "$srcdir/$p"
\tdone
}
"""


def run(*args, cwd=None, check=True):
    return subprocess.run(
        [str(a) for a in args], cwd=cwd, check=check, capture_output=True, text=True
    )


def git(repo, *args):
    return run(
        "git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@t",
        "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", *args,
    ).stdout.strip()


@pytest.fixture()
def world(tmp_path):
    up = tmp_path / "up"
    up.mkdir()
    git(up, "init", "-q", "-b", "main")
    (up / "a.txt").write_text("".join(f"a{i}\n" for i in range(20)))
    (up / "b.txt").write_text("b1\nb2\nb3\n")
    (up / "c.txt").write_text("c1\nc2\nc3\n")
    git(up, "add", "-A")
    git(up, "commit", "-q", "-m", "base")
    git(up, "tag", "-a", "-m", "t", "v01.00.00.01")
    old = git(up, "rev-parse", "HEAD")

    pkg = tmp_path / "pkg"
    pkg.mkdir()
    # 0001: diff -u with a preamble and no git headers.
    (pkg / "0001-plain-diff.patch").write_text(
        "Free text explaining 0001.\n\n"
        "--- a/a.txt\t2026-01-01 00:00:00.000000000 +0000\n"
        "+++ b/a.txt\t2026-01-01 00:00:00.000000000 +0000\n"
        "@@ -9,3 +9,3 @@\n a8\n-a9\n+A9\n a10\n"
    )
    # 0002 and 0003: git diffs, 0003 with a preamble.
    (up / "b.txt").write_text("b1\nB2\nb3\n")
    (pkg / "0002-merged-upstream.patch").write_text(git(up, "diff") + "\n")
    git(up, "checkout", "-q", "b.txt")
    (up / "c.txt").write_text("c1\nC2\nc3\n")
    (pkg / "0003-conflicts.patch").write_text(
        "Upstream PR #1, ported.\n\n" + git(up, "diff") + "\n"
    )
    git(up, "checkout", "-q", "c.txt")
    (pkg / "BambuStudio.desktop").write_text("[Desktop Entry]\n")
    (pkg / "PKGBUILD").write_text(PKGBUILD % (old, old[:8]))
    shutil.copytree(ROOT / "ci", pkg / "ci")

    # The new upstream release: two lines more at the top of a.txt (an offset for 0001),
    # 0002's change merged, and c.txt line 2 rewritten (0003 conflicts).
    (up / "a.txt").write_text("new0\nnew1\n" + "".join(f"a{i}\n" for i in range(20)))
    (up / "b.txt").write_text("b1\nB2\nb3\n")
    (up / "c.txt").write_text("c1\nc2 upstream\nc3\n")
    git(up, "commit", "-q", "-am", "upstream changes")
    git(up, "tag", "-a", "-m", "t", "v01.00.00.02")
    return up, pkg


def test_series_order_follows_prepare(world):
    _, pkg = world
    out = run("bash", PORT / "series.sh", pkg).stdout.split()
    assert out == [
        "0002-merged-upstream.patch",
        "0001-plain-diff.patch",
        "0003-conflicts.patch",
    ]


def test_port_drop_keep_rewrite_and_pkgbuild(world, tmp_path):
    up, pkg = world
    base = tmp_path / "base"  # main as it was: pkgbuild.py reads the old series there
    shutil.copytree(pkg, base)
    before = {p.name: p.read_bytes() for p in pkg.glob("*.patch")}
    start = run("bash", PORT / "rebase-series.sh", "v01.00.00.02", up, pkg, check=False)
    assert start.returncode == 2, start.stdout + start.stderr
    assert "0003-conflicts.patch" in start.stdout
    # The porter resolves the conflict: keep upstream's wording, apply the patch's intent.
    (up / "c.txt").write_text("c1\nC2 upstream\nc3\n")
    git(up, "add", "c.txt")
    git(up, "am", "--continue")
    out = run("bash", PORT / "export-series.sh", "v01.00.00.02", up, pkg).stdout
    assert "dropped: 0002-merged-upstream.patch" in out
    assert "unchanged: 0001-plain-diff.patch" in out
    assert "rewritten: 0003-conflicts.patch" in out
    # Unchanged means byte for byte, even though upstream moved the lines (offset).
    assert (pkg / "0001-plain-diff.patch").read_bytes() == before["0001-plain-diff.patch"]
    assert not (pkg / "0002-merged-upstream.patch").exists()
    new3 = (pkg / "0003-conflicts.patch").read_text()
    assert new3.startswith("Upstream PR #1, ported.\n\ndiff --git a/c.txt b/c.txt\n")
    assert "+C2 upstream" in new3

    # The exported series applies with patch(1) in prepare() order, as makepkg does it.
    wt = tmp_path / "wt"
    git(up, "worktree", "add", "-q", "--detach", wt, "v01.00.00.02")
    for name in ("0001-plain-diff.patch", "0003-conflicts.patch"):
        run("patch", "-Np1", "-i", pkg / name, cwd=wt)
    assert (wt / "c.txt").read_text() == "c1\nC2 upstream\nc3\n"

    # The derived PKGBUILD.
    patches = tmp_path / "patches"
    patches.mkdir()
    for p in pkg.glob("*.patch"):
        shutil.copy(p, patches)
    new = git(up, "rev-parse", "v01.00.00.02^{commit}")
    text = run(
        sys.executable, "-I", ROOT / "ci/auto-port/pkgbuild.py", base, patches,
        "v01.00.00.02", new, f"1.0.0.2.r0.g{new[:8]}",
    ).stdout
    old = (pkg / "PKGBUILD").read_text()
    assert f"_commit={new}\n" in text and "_tag=v01.00.00.02\n" in text
    assert f"pkgver=1.0.0.2.r0.g{new[:8]}\n" in text and "pkgrel=3\n" in text
    assert "0002-merged-upstream.patch" not in text
    assert "\tfor p in 0001-plain-diff.patch 0003-conflicts.patch; do\n" in text

    def sha(name):
        return hashlib.sha256((pkg / name).read_bytes()).hexdigest()

    assert (
        "sha256sums=('SKIP'\n"
        f"            '{sha('BambuStudio.desktop')}'\n"
        f"            '{sha('0001-plain-diff.patch')}'\n"
        f"            '{sha('0003-conflicts.patch')}')\n"
    ) in text
    # Nothing else changed: the same line count minus the two source/sum lines and the
    # single patch line of 0002.
    assert len(text.splitlines()) == len(old.splitlines()) - 3


def test_pkgbuild_refuses_new_or_odd_patch_files(world, tmp_path):
    up, pkg = world
    commit = git(up, "rev-parse", "v01.00.00.02^{commit}")
    for bad in ("0009-new.patch", "notes.txt"):
        d = tmp_path / bad
        d.mkdir()
        shutil.copy(pkg / "0001-plain-diff.patch", d)
        (d / bad).write_text("x\n")
        r = run(
            sys.executable, "-I", ROOT / "ci/auto-port/pkgbuild.py", pkg, d,
            "v01.00.00.02", commit, f"1.0.0.2.r0.g{commit[:8]}", check=False,
        )
        assert r.returncode != 0 and bad in r.stderr


def test_export_refuses_conflict_markers_in_the_porter_environment(world, tmp_path):
    """The porter runs export through port_mcp.py's git environment. A series that still
    holds conflict markers must fail the export there (an earlier environment made
    git diff die inside the check, which then passed)."""
    sys.path.insert(0, str(PORT))
    import port_mcp

    up, pkg = world
    home = tmp_path / "home"
    home.mkdir()
    env = port_mcp.git_env(str(home))
    env.update(
        GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t",
        GIT_COMMITTER_EMAIL="t@t",
    )
    start = subprocess.run(
        ["bash", PORT / "rebase-series.sh", "v01.00.00.02", up, pkg],
        env=env, capture_output=True, text=True,
    )
    assert start.returncode == 2, start.stdout + start.stderr
    # Resolve badly: leave the markers in and force them through git add.
    subprocess.run(["git", "-C", up, "add", "c.txt"], env=env, check=True)
    subprocess.run(["git", "-C", up, "am", "--continue"], env=env, check=True,
                   capture_output=True)
    out = subprocess.run(
        ["bash", PORT / "export-series.sh", "v01.00.00.02", up, pkg],
        env=env, capture_output=True, text=True,
    )
    assert out.returncode != 0
    assert "conflict markers in the series" in out.stderr
    assert "external diff died" not in out.stderr
