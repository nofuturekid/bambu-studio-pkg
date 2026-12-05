"""Quote the porter's PR notes (Claude's output) for the landing pull request body.

Runs in the auto-port's land job. The notes are untrusted text: upstream content can steer
the porter, and a closing keyword ("Fixes #12", "closes owner/repo#3", "resolves
https://github.com/.../issues/4") in a merged pull request's body closes that issue, an
@mention notifies someone. So the text is

  - neutralised: a zero-width space after the first letter of every closing keyword that
    precedes a reference, and after every "@" that starts a mention;
  - put in a fenced code block whose fence is longer than any backtick run in the text,
    with every line ending normalised to "\\n" (Markdown also ends lines at a lone "\\r",
    which an indented block would not cover), so no line can close the block early;
  - cut to MAX_CHARS, so the body stays under GitHub's 65536-character limit.

The pipeline's own "Fixes #<issue>" lines are written outside, by the land job.

Usage: pr_body.py <pr-body.md>   (writes the fenced block to stdout)
"""

import re
import sys

MAX_CHARS = 50_000
ZWSP = "\u200b"

# A closing keyword followed by a reference: #N, owner/repo#N, or an issue or pull URL.
CLOSING = re.compile(
    r"\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\b"
    r"(?=\s*:?\s*(?:[\w.-]+/[\w.-]+#\d|#\d|https?://))",
    re.IGNORECASE,
)
MENTION = re.compile(r"(?<!\w)@(?=[A-Za-z0-9])")
BACKTICKS = re.compile(r"`+")


def neutralise(text):
    text = CLOSING.sub(lambda m: m.group(0)[0] + ZWSP + m.group(0)[1:], text)
    return MENTION.sub("@" + ZWSP, text)


def quote(text):
    text = text.replace("\r\n", "\n").replace("\r", "\n").replace("\0", "")
    if len(text) > MAX_CHARS:
        text = text[:MAX_CHARS] + "\n[... cut at %d characters]" % MAX_CHARS
    text = neutralise(text).rstrip("\n")
    longest = max((len(run) for run in BACKTICKS.findall(text)), default=0)
    fence = "`" * max(3, longest + 1)
    return f"{fence}text\n{text}\n{fence}\n"


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8", errors="replace", newline="") as f:
        sys.stdout.write(quote(f.read()))
