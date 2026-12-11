"""Turn `flutter test` output into GitHub annotations.

The raw workflow log is large and not always reachable through the API, so this
script re-emits each failing test as a single `::error` annotation. The
annotations API then shows which expectation broke and where.

Two `flutter test` renderings are understood:

* the default/compact reporter: ``00:03 +12 -1: test/a_test.dart: name [E]``
* the expanded reporter:  ``✅ test/a_test.dart: name`` / ``❌ test/a_test.dart: name``
"""
from __future__ import annotations

import re
import sys

MAX_ANNOTATIONS = 20
MAX_CHARS = 800
MAX_DETAIL_LINES = 10

COMPACT_ERROR = re.compile(r"\[E\]\s*$")
COUNTER = re.compile(r"^\d\d:\d\d\s+[+-]?\d*(\s*[+-]\d+)*:\s*")
EXPANDED = re.compile(r"^(❌|⏳|✅)\s*(\S+\.dart):\s*(.*)$")
DETAIL = re.compile(r"^\s+(Expected|Actual|Which|which|Error|Exception|.*Exception:|\[E\])")
NOISE = re.compile(r"^(?:package:|dart:|\d\d:\d\d)")


def clean(text: str) -> str:
    return text.replace("%", "%25").replace("\r", "").replace("\n", " ").strip()


def main(path: str) -> int:
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            lines = handle.read().splitlines()
    except OSError as error:
        print(f"::warning::could not read {path}: {error}")
        return 0

    failures: list[tuple[str, list[str]]] = []
    current: list[str] | None = None

    for line in lines:
        expanded = EXPANDED.match(line.strip())
        if expanded and expanded.group(1) == "❌":
            failures.append((f"{expanded.group(2)}: {expanded.group(3)}".strip(), []))
            current = failures[-1][1]
            continue
        if expanded:
            current = None
            continue
        if COMPACT_ERROR.search(line):
            failures.append((COUNTER.sub("", line.replace("[E]", "")).strip(), []))
            current = failures[-1][1]
            continue
        if current is not None and DETAIL.match(line) and len(current) < MAX_DETAIL_LINES:
            current.append(line.strip())
        elif current is not None and line.strip() and not NOISE.match(line.strip()):
            if len(current) < MAX_DETAIL_LINES:
                current.append(line.strip())
        elif not line.strip():
            current = None

    if not failures:
        tail = [line.strip() for line in lines[-15:] if line.strip()]
        message = clean(" / ".join(tail))[:MAX_CHARS] or "flutter test failed without a parsable message"
        print(f"::error title=flutter test::{message}")
        return 0

    seen: set[str] = set()
    emitted = 0
    for title, details in failures:
        if title in seen:
            continue
        seen.add(title)
        message = clean(" | ".join(details)) or "test failed (see build-logs artifact)"
        print(f"::error title={clean(title)[:150]}::{message[:MAX_CHARS]}")
        emitted += 1
        if emitted >= MAX_ANNOTATIONS:
            print(f"::warning::{len(failures) - emitted} further failing tests not annotated")
            break
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "test.log"))
