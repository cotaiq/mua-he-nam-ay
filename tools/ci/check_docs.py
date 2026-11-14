#!/usr/bin/env python3
"""The `docs` job: README must not claim a test count the repo does not have.

README said 954 while the suite ran 1.114 - a doc that lies about the tests is
how the number drifts again. The single source of truth is
.github/ci/min_tests.txt; every count README states has to match it.

    python tools/ci/check_docs.py
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
README = ROOT / "README.md"
FLOOR = ROOT / ".github/ci/min_tests.txt"

# "1.114 bài kiểm thử" (Vietnamese thousands dot) and the shields.io badge
# "unit%20tests-1%2C114%20passing".
CLAIMS = [
    re.compile(r"([\d][\d.,]*)\s*bài kiểm thử"),
    re.compile(r"unit%20tests-([\d.,%2C%2c]+?)%20passing"),
]


def count(text: str) -> int:
    return int(re.sub(r"[.,]|%2C|%2c", "", text))


def total_tests() -> int:
    # First non-comment line: min_tests.txt carries its own explanation.
    for raw in FLOOR.read_text().splitlines():
        line = raw.split("#", 1)[0].strip()
        if line:
            return int(line)
    raise ValueError(".github/ci/min_tests.txt has no number")


def main() -> int:
    floor = total_tests()
    text = README.read_text("utf-8", "replace")
    seen = []
    for rx in CLAIMS:
        for m in rx.finditer(text):
            seen.append((m.group(1), count(m.group(1))))
    errors = []
    if not seen:
        errors.append("README.md does not state the unit test count (expected e.g. '%d bài kiểm thử')" % floor)
    for raw, n in seen:
        if n != floor:
            errors.append(f"README.md states {n} tests, the suite has {floor} (.github/ci/min_tests.txt)")
    for e in errors:
        print(f"::error::{e}")
    if not errors:
        print(f"OK: README states {floor} tests")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
