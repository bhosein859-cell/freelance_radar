"""Turn `flutter test` results into GitHub annotations.

The raw workflow log is large and not always retrievable through the API, so
this script re-emits every failing test as its own `::error` annotation. The
annotations API then shows the exact expectation that broke.

Primary input is the machine-readable reporter (`flutter test --reporter json`,
one JSON object per line). Plain-text logs are still understood as a fallback.

Exit code is 0 when the file merely described passing tests, 1 when at least
one test failed — so the script itself can gate the workflow.
"""
from __future__ import annotations

import json
import re
import sys

MAX_ANNOTATIONS = 20
MAX_CHARS = 900

COMPACT_ERROR = re.compile(r"\[E\]\s*$")
COUNTER = re.compile(r"^\d\d:\d\d\s+[+-]?\d*(\s*[+-]\d+)*:\s*")
EXPANDED_FAIL = re.compile(r"^\s*❌\s*(\S+\.dart):\s*(.*)$")


def _short(text: str, limit: int = MAX_CHARS) -> str:
    text = " ".join(text.replace("%", "%25").split())
    return text[:limit]


def report_json(lines: list[str]) -> int:
    names: dict[int, str] = {}
    suites: dict[int, str] = {}
    errors: dict[int, list[str]] = {}
    failed: list[int] = []
    passed = 0

    for line in lines:
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            event = json.loads(line)
        except json.JSONDecodeError:
            continue
        kind = event.get("type")
        test_id = event.get("testID")
        if kind == "suite" and "suite" in event:
            suite = event["suite"]
            suites[suite.get("id")] = str(suite.get("path", ""))
        elif kind == "testStart":
            test = event.get("test") or {}
            names[test.get("id")] = str(test.get("name", ""))
        elif kind == "error":
            if isinstance(test_id, int):
                message = event.get("error") or ""
                stack = event.get("stackTrace") or ""
                location = ""
                # The last frame is usually the app code that threw; short
                # absolute paths ("/home/runner/work/..." / "D:/a/...") so the
                # annotation stays readable.
                frames = re.findall(r"[^\s(]+\.dart:\d+:\d+", stack)
                if frames:
                    location = " <- ".join(
                        re.sub(r"^(?:file://)?(?:/home/runner/work/[^/]+/[^/]+/|[A-Za-z]:(?:/|\\)+a(?:/|\\)+[^/\\]+(?:/|\\)+[^/\\]+(?:/|\\)+)", "", frame)
                        for frame in frames[:3]
                    )
                errors.setdefault(test_id, []).append(
                    f"{message} {('@ ' + location) if location else ''}".strip()
                )
        elif kind == "testDone":
            if event.get("hidden"):
                continue
            if event.get("result") == "success":
                passed += 1
            else:
                failed.append(test_id)

    if not failed:
        print(f"::notice::{passed} tests passed, 0 failed")
        return 0

    for index, test_id in enumerate(failed[:MAX_ANNOTATIONS]):
        title = names.get(test_id, f"test #{test_id}")
        detail = " | ".join(errors.get(test_id, [])) or "test failed (see test.json artifact)"
        print(f"::error title={_short(title, 150)}::{_short(detail)}")
        _ = index
    if len(failed) > MAX_ANNOTATIONS:
        print(f"::warning::{len(failed) - MAX_ANNOTATIONS} further failing tests not annotated")
    print(f"::error::{passed} tests passed, {len(failed)} failed")
    return 1


def report_text(lines: list[str]) -> int:
    failures: list[tuple[str, list[str]]] = []
    current: list[str] | None = None
    for line in lines:
        expanded = EXPANDED_FAIL.match(line)
        if expanded:
            failures.append((f"{expanded.group(1)}: {expanded.group(2)}".strip(), []))
            current = failures[-1][1]
            continue
        if COMPACT_ERROR.search(line):
            failures.append((COUNTER.sub("", line.replace("[E]", "")).strip(), []))
            current = failures[-1][1]
            continue
        if current is not None and line.strip() and len(current) < 10:
            current.append(line.strip())
        elif not line.strip():
            current = None

    if not failures:
        tail = [line.strip() for line in lines[-10:] if line.strip()]
        print(f"::error title=flutter test::{_short(' / '.join(tail)) or 'test run failed'}")
        return 1

    for title, details in failures[:MAX_ANNOTATIONS]:
        print(f"::error title={_short(title, 150)}::{_short(' | '.join(details) or 'test failed')}")
    print(f"::error::{len(failures)} failing test(s) found in the plain-text log")
    return 1


def main(path: str) -> int:
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            lines = handle.read().splitlines()
    except OSError as error:
        print(f"::warning::could not read {path}: {error}")
        return 0

    if any(line.lstrip().startswith('{"') for line in lines):
        return report_json(lines)
    return report_text(lines)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "test.json"))
