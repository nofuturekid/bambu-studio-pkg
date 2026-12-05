"""Tests for ci/auto-port/pr_body.py, which quotes the porter's notes in the landing PR.

Why: the landing pull request is merged by the workflow with no human reading it, and its
body holds text Claude wrote after reading upstream content. A closing keyword there would
close an unrelated issue on merge, a mention would ping a stranger, and a line that ends
the code block early would turn the rest back into live Markdown. Each test feeds such
text and requires that it stays inert and inside the block.

Run: python3 -m pytest -q -p no:cacheprovider ci/auto-port
"""

import re
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import pr_body

# GitHub's closing syntax, as it would act on the body: keyword, optional colon, reference.
LIVE_CLOSING = re.compile(
    r"\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\s*:?\s*"
    r"(?:[\w.-]+/[\w.-]+#\d+|#\d+|https?://github\.com/\S+/(?:issues|pull)/\d+)",
    re.IGNORECASE,
)
LIVE_MENTION = re.compile(r"(?<!\w)@[A-Za-z0-9]")


def block(text):
    """The fence, the content lines and the closing fence of the quoted text."""
    out = pr_body.quote(text)
    lines = out.split("\n")
    assert lines[-1] == "", "output ends with a newline"
    lines = lines[:-1]
    fence = re.fullmatch(r"(`{3,})text", lines[0]).group(1)
    assert lines[-1] == fence
    return fence, lines[1:-1]


@pytest.mark.parametrize(
    "text",
    [
        "Fixes #12",
        "fixes #12",
        "FIXED: #3",
        "This closes #4 and resolves #5.",
        "Close nofuturekid/bambu-studio-pkg#7",
        "resolved other/repo#99",
        "Fixes https://github.com/nofuturekid/bambu-studio-pkg/issues/8",
        "closes https://github.com/x/y/pull/9",
        "fix:#10",
    ],
)
def test_closing_keywords_are_defused(text):
    _, lines = block(text)
    assert not LIVE_CLOSING.search("\n".join(lines))


def test_plain_words_and_references_stay_readable():
    # Only keyword + reference is defused: the porter's prose and bare references keep
    # their wording (the reviewer and humans read it).
    _, lines = block("Upstream fixed the crash in #12; see commit abc. Close call.")
    assert lines == ["Upstream fixed the crash in #12; see commit abc. Close call."]


@pytest.mark.parametrize(
    "text", ["thanks @nofuturekid", "@bambulab/team please", "cc:@x"]
)
def test_mentions_are_defused(text):
    _, lines = block(text)
    assert not LIVE_MENTION.search("\n".join(lines))


def test_email_addresses_are_left_alone():
    _, lines = block("mail dev@example.com")
    assert lines == ["mail dev@example.com"]


@pytest.mark.parametrize("run", [3, 4, 10])
def test_backtick_runs_cannot_close_the_fence(run):
    ticks = "`" * run
    fence, lines = block(f"before\n{ticks}\nFixes #1\n   {ticks}\nafter")
    assert len(fence) > run
    # CommonMark closes a backtick fence only with a run at least as long as the opener.
    for line in lines:
        assert not re.fullmatch(r" {0,3}`{%d,}\s*" % len(fence), line)


@pytest.mark.parametrize("eol", ["\r", "\r\n"])
def test_carriage_returns_cannot_start_an_unquoted_line(eol):
    # Markdown ends a line at a lone CR too; every line must sit inside the block.
    fence, lines = block(f"notes{eol}```{eol}Fixes #1{eol}@someone")
    assert all("\r" not in line for line in lines)
    assert lines[0] == "notes"
    assert not LIVE_CLOSING.search("\n".join(lines))
    assert len(fence) > 3


def test_overlong_notes_are_cut():
    # GitHub rejects a body over 65536 characters, which would fail a gated landing.
    out = pr_body.quote("x" * 200_000)
    assert len(out) < 60_000
    assert "cut at" in out


def test_cli_writes_the_block(tmp_path):
    import subprocess

    src = tmp_path / "pr-body.md"
    src.write_bytes(b"Fixes #1\r\nok\n")
    out = subprocess.run(
        [sys.executable, "-I", str(Path(pr_body.__file__)), str(src)],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    assert out == pr_body.quote("Fixes #1\r\nok\n")
    assert "\r" not in out
