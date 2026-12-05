"""Commit the porter's patch set to the port branch through the GitHub API.

Runs in the auto-port round's publish job, which holds the write token; the porter job that
produced the files has none. Commits created through the API with the workflow token are
signed by GitHub, as the main ruleset requires.

Environment:
  IN_DIR      the porter's artifact; only IN_DIR/patches/NNNN-*.patch is used
  BASE_DIR    trusted checkout of main as the port started (ci/, PKGBUILD, the old series)
  PARENT_DIR  checkout of PARENT (to compare against)
  PARENT      the commit the new one goes on (main for round 1, the branch head for round 2)
  TAG, COMMIT, PKGVER   the upstream release the series was ported to (ci/plan.sh entry)
  BRANCH      port/<tag>
  ROUND       1 creates BRANCH, 2 fast-forwards it
  DRY_RUN     true: commit even when nothing changed (the dry run still runs every gate)
  MESSAGE     commit message
  GH_TOKEN, GITHUB_REPOSITORY, GITHUB_API_URL, GITHUB_OUTPUT

The PKGBUILD is not taken from the porter: ci/auto-port/pkgbuild.py derives it from main's
PKGBUILD and the patch set (the gate derives it again and compares). The patch set may
only keep, change or drop patches of main's series; anything else fails the job.

Writes to GITHUB_OUTPUT: changed=true|false (the commit differs from PARENT),
patches_changed=true|false (the patch set differs from main's), head=<sha>.
"""

import base64
import json
import os
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

PATCH = re.compile(r"^[0-9]{4}-[A-Za-z0-9._-]{1,80}\.patch$")
MAX_BYTES = 2_000_000


def fail(msg):
    print(f"::error::{msg}", file=sys.stderr)
    sys.exit(1)


def read_set(directory, strict):
    files = {}
    for path in sorted(Path(directory).iterdir()):
        name = path.name
        if not PATCH.match(name):
            if strict:
                fail(f"unexpected file in the porter's output: {name!r}")
            continue
        if path.is_symlink() or not path.is_file():
            fail(f"not a regular file: {name}")
        data = path.read_bytes()
        if len(data) > MAX_BYTES:
            fail(f"too large: {name}")
        files[name] = data
    if not files:
        fail(f"no patches in {directory}")
    return files


def api(method, path, body=None):
    url = f"{os.environ['GITHUB_API_URL']}/repos/{os.environ['GITHUB_REPOSITORY']}{path}"
    req = urllib.request.Request(
        url, method=method, data=None if body is None else json.dumps(body).encode()
    )
    req.add_header("Authorization", f"Bearer {os.environ['GH_TOKEN']}")
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("X-GitHub-Api-Version", "2022-11-28")
    with urllib.request.urlopen(req) as resp:
        return json.load(resp)


def output(**values):
    with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as out:
        out.writelines(f"{key}={value}\n" for key, value in values.items())


def main():
    env = os.environ
    base, parent_dir = Path(env["BASE_DIR"]), Path(env["PARENT_DIR"])
    parent = env["PARENT"]
    if not re.fullmatch(r"[0-9a-f]{40}", parent):
        fail("PARENT is not a commit id")
    new = read_set(Path(env["IN_DIR"], "patches"), strict=True)
    pkgbuild = subprocess.run(
        [
            sys.executable, "-I", str(base / "ci/auto-port/pkgbuild.py"),
            str(base), str(Path(env["IN_DIR"], "patches")),
            env["TAG"], env["COMMIT"], env["PKGVER"],
        ],
        check=True,
        capture_output=True,
    ).stdout
    old = read_set(parent_dir, strict=False)
    main_set = read_set(base, strict=False)
    old_pkgbuild = (parent_dir / "PKGBUILD").read_bytes()

    tree = []
    for name, data in new.items():
        if old.get(name) != data:
            blob = api(
                "POST", "/git/blobs",
                {"content": base64.b64encode(data).decode(), "encoding": "base64"},
            )
            tree.append({"path": name, "mode": "100644", "type": "blob", "sha": blob["sha"]})
    for name in old.keys() - new.keys():
        tree.append({"path": name, "mode": "100644", "type": "blob", "sha": None})
    if pkgbuild != old_pkgbuild:
        tree.append(
            {"path": "PKGBUILD", "mode": "100644", "type": "blob", "content": pkgbuild.decode()}
        )
    patches_changed = str(new != main_set).lower()
    print(f"patch set differs from main: {patches_changed}; files to commit: {len(tree)}")
    for entry in tree:
        print(f"  {entry['path']}: {'deleted' if entry.get('sha', 1) is None else 'changed'}")

    if not tree and env.get("DRY_RUN") != "true":
        print("Nothing differs from the parent: nothing to publish.")
        output(changed="false", patches_changed=patches_changed, head=parent)
        return

    parent_tree = api("GET", f"/git/commits/{parent}")["tree"]["sha"]
    new_tree = (
        api("POST", "/git/trees", {"base_tree": parent_tree, "tree": tree})["sha"]
        if tree
        else parent_tree  # dry run that reproduced the parent: an empty commit
    )
    commit = api(
        "POST", "/git/commits",
        {"message": env["MESSAGE"], "tree": new_tree, "parents": [parent]},
    )
    sha = commit["sha"]
    branch = env["BRANCH"]
    if env["ROUND"] == "1":
        api("POST", "/git/refs", {"ref": f"refs/heads/{branch}", "sha": sha})
    else:
        api("PATCH", f"/git/refs/heads/{branch}", {"sha": sha, "force": False})
    print(f"Committed {sha} to {branch} (signature verified: {commit['verification']['verified']})")
    output(changed=str(bool(tree)).lower(), patches_changed=patches_changed, head=sha)


main()
