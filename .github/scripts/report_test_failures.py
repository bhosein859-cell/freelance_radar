"""Turn `flutter test` output into GitHub annotations.

Workflow logs are large, and the raw job log is not always reachable through
the API, so each failing test is re-emitted as one `::error` annotation. The
annotations API then shows exactly which expectation broke.
"""
from __future__ import annotations

import re
import sys

MAX_ANNOTATIONS = 20
MAX_CHARS = 800
MAX_DETAIL_LINES = 8

# "00:03 +12 -1: test/foo_test.dart: group name test name [E]"
TEST_ERROR = re.compile(r"\[E\]\s*$")
COUNTER = re.compile(r"^\d\d:\d\d\s+[+-]?\d*(\s*[+-]\d+)*:\s*")
DETAIL = re.compile(r"^\s+(Expected|Actual|Which|which|Error|Exception|.*Exception:|\[E\])")


def clean(text: str) -> str:
    return text.replace("%", "%25").replace("\r", "").replace("\n", " ").strip()


def main(path: str) -> int:
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            lines = handle.read().splitlines()
    except OSError as error:
        print(f"::warning::could not read {path}: {error}")
        return 0

    blocks: list[tuple[str, list[str]]] = []
    for line in lines:
        if TEST_ERROR.search(line):
            blocks.append((COUNTER.sub("", line.replace("[E]", "")).strip(), []))
        elif blocks and DETAIL.match(line) and len(blocks[-1][1]) < MAX_DETAIL_LINES:
            blocks[-1][1].append(line.strip())

    if not blocks:
        tail = [line.strip() for line in lines[-15:] if line.strip()]
        message = clean(" / ".join(tail))[:MAX_CHARS] or "flutter test failed without a parsable message"
        print(f"::error title=flutter test::{message}")
        return 0

    seen: set[str] = set()
    emitted = 0
    for title, details in blocks:
        if title in seen:
            continue
        seen.add(title)
        message = clean(" | ".join(details)) or "test failed (see log)"
        print(f"::error title={clean(title)[:150]}::{message[:MAX_CHARS]}")
        emitted += 1
        if emitted >= MAX_ANNOTATIONS:
            print(f"::warning::{len(blocks) - emitted} further failing tests not annotated")
            break
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "test.log"))
