"""Tests for the auto-port workflows' safety wiring (auto-port.yml, auto-port-round.yml).

Why: the pipeline merges without a human, so three properties of the workflow files are
load-bearing and easy to lose in an edit:
  - the check run "required" on a port head is green only after the gate passed (the main
    ruleset trusts it; a rejected head with a green check could be merged by hand);
  - port/<tag> is deleted whenever nothing landed, or the tag can never be ported again;
  - one concurrency group covers build-triggered runs and dispatches alike, so the same tag
    is never ported twice in parallel.
The ci-status step's script runs here with a fake `gh`, so its decision is tested, not
just its text.

Run: python3 -m pytest -q -p no:cacheprovider ci/auto-port
"""

import json
import os
import shutil
import subprocess
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[2]
WORKFLOWS = ROOT / ".github/workflows"
HEAD = "a" * 40


def load(name):
    return yaml.safe_load((WORKFLOWS / name).read_text())


def ci_status_conclusion(tmp_path, **env):
    """Run the ci-status step with a fake gh and return the check run it would create."""
    job = load("auto-port-round.yml")["jobs"]["ci-status"]
    (script,) = [s["run"] for s in job["steps"] if "run" in s]
    fake = tmp_path / "bin"
    fake.mkdir()
    (fake / "gh").write_text(
        f'#!/bin/bash\ncat >"{tmp_path}/check.json"\necho created\n'
    )
    (fake / "gh").chmod(0o755)
    run_env = {
        "PATH": f"{fake}:{os.environ['PATH']}",
        "HEAD": HEAD,
        "CI_SHA": HEAD,
        "CI_RESULT": "success",
        "GATE_OK": "true",
        "RUN_URL": "https://example.invalid/run",
        "GITHUB_REPOSITORY": "o/r",
        **env,
    }
    subprocess.run(["bash", "-eo", "pipefail", "-c", script], env=run_env, check=True)
    return json.loads((tmp_path / "check.json").read_text())


@pytest.mark.skipif(shutil.which("jq") is None, reason="jq not installed")
class TestRequiredCheck:
    def test_green_only_when_build_and_gate_passed(self, tmp_path):
        check = ci_status_conclusion(tmp_path)
        assert check["name"] == "required"
        assert check["head_sha"] == HEAD
        assert check["conclusion"] == "success"

    @pytest.mark.parametrize("gate_ok", ["false", ""])
    def test_gate_said_no_means_red(self, tmp_path, gate_ok):
        # The review rejected or a hard gate failed, although the build passed.
        assert (
            ci_status_conclusion(tmp_path, GATE_OK=gate_ok)["conclusion"] == "failure"
        )

    def test_failed_build_means_red(self, tmp_path):
        assert (
            ci_status_conclusion(tmp_path, CI_RESULT="failure")["conclusion"]
            == "failure"
        )

    def test_build_of_another_commit_means_red(self, tmp_path):
        assert (
            ci_status_conclusion(tmp_path, CI_SHA="b" * 40)["conclusion"] == "failure"
        )


def test_required_check_waits_for_the_gate():
    job = load("auto-port-round.yml")["jobs"]["ci-status"]
    assert "gate" in job["needs"]
    assert job["env"]["GATE_OK"] == "${{ needs.gate.outputs.ok }}"


def test_port_branch_is_deleted_whenever_nothing_merged():
    jobs = load("auto-port.yml")["jobs"]
    cleanup = jobs["cleanup"]
    assert "land" in cleanup["needs"]
    cond = " ".join(cleanup["if"].split())
    # Not tied to a round's head output: publish can create the branch and then fail.
    assert cond == (
        "always() && needs.detect.outputs.port == 'true' && needs.land.outputs.merged != 'true'"
    )
    (step,) = cleanup["steps"]
    assert "git/refs/heads/port/$TAG" in step["run"]


def test_one_concurrency_group_for_every_trigger():
    wf = load("auto-port.yml")
    triggers = wf[True] if True in wf else wf["on"]  # PyYAML reads `on:` as True
    assert {"workflow_run", "workflow_dispatch"} <= set(triggers)
    group = wf["concurrency"]["group"]
    # A constant: no expression that differs between a build run and a dispatch (event,
    # ref, inputs), so both queue behind each other.
    assert "${{" not in group
    assert wf["concurrency"]["cancel-in-progress"] is False
    # No job-level group that would let a round run outside it.
    for name in ("auto-port.yml", "auto-port-round.yml"):
        for job in load(name)["jobs"].values():
            assert "concurrency" not in job
