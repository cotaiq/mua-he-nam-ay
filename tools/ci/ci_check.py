#!/usr/bin/env python3
"""The CI's only judge: it reads the logs, never the exit codes.

A Godot run can pass and still exit non-zero (a RID leak at shutdown), and it
can fail after printing nothing at all (killed runner). So every job here has
to find its own summary line in stdout, and a missing line is a failure.

    python tools/ci/ci_check.py parse parse.log
    python tools/ci/ci_check.py tests tests.log
    python tools/ci/ci_check.py data  data.log

Exit code 0 only when the log says so. Design: TECH-DESIGN §2.3.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
# 263 scripts under game/ + the 13 at the root. ui/ is scanned too but is empty
# today. A number below this means the scan lost its scope, not that the game
# got smaller: raise it when scripts are added.
MIN_FILES = 276


def read(path: str) -> str:
    # CI redirects with bash (UTF-8), but a dev on Windows gets UTF-16 from
    # PowerShell's `>`; decode both so the same command works in both places.
    raw = pathlib.Path(path).read_bytes()
    if raw.startswith((b"\xff\xfe", b"\xfe\xff")) or b"\x00" in raw[:200]:
        return raw.decode("utf-16", "replace").lstrip("\ufeff")
    return raw.decode("utf-8", "replace").lstrip("\ufeff")


def check_parse(text: str) -> list[str]:
    errors = []
    if re.search(r"^PARSE FAIL: ", text, re.M):
        errors += ["parse: " + line for line in re.findall(r"^PARSE FAIL: .*$", text, re.M)]
    if "SCRIPT ERROR" in text:
        errors.append("parse: a script raised SCRIPT ERROR while loading")
    m = re.search(r"^PARSE CHECK ALL: (\d+) files scanned, failures: (\d+)\s*$", text, re.M)
    if not m:
        errors.append("parse: no 'PARSE CHECK ALL: <n> files scanned, failures: <m>' line (crashed early?)")
        return errors
    files, failures = int(m.group(1)), int(m.group(2))
    if failures:
        errors.append(f"parse: {failures} script(s) do not compile")
    if files < MIN_FILES:
        errors.append(f"parse: scanned {files} files, the floor is {MIN_FILES} (scope shrank)")
    return errors


def read_total() -> int:
    """The suite's total test count: first non-comment line of min_tests.txt.

    Total, not floor: every test either runs or is skipped for want of assets,
    so run + skipped has to equal this and no suite can disappear silently.
    """
    for raw in (ROOT / ".github/ci/min_tests.txt").read_text().splitlines():
        line = raw.split("#", 1)[0].strip()
        if line:
            return int(line)
    raise ValueError(".github/ci/min_tests.txt has no number")


def check_tests(text: str) -> list[str]:
    errors = []
    if re.search(r"^FAIL ", text, re.M):
        errors += ["tests: " + line for line in re.findall(r"^FAIL .*$", text, re.M)]
    if re.search(r"^TESTS FAILED", text, re.M):
        errors.append("tests: the runner reported failures")
    m = re.search(r"^TESTS PASSED: (\d+) run, (\d+) failed(?:, (\d+) skipped)?", text, re.M)
    if not m:
        if not re.search(r"^TESTS FAILED", text, re.M):
            errors.append("tests: no 'TESTS PASSED: <n> run, 0 failed[, <k> skipped]' line (crashed early?)")
        return errors
    ran, failed, skipped = int(m.group(1)), int(m.group(2)), int(m.group(3) or 0)
    total = read_total()
    if failed:
        errors.append(f"tests: {failed} failed")
    if ran + skipped != total:
        errors.append(
            f"tests: {ran} ran + {skipped} skipped = {ran + skipped}, expected {total} "
            "(.github/ci/min_tests.txt) - a suite went missing"
        )
    return errors


def check_data(text: str) -> list[str]:
    errors = []
    if re.search(r"^DATA PROBLEM: ", text, re.M):
        errors += ["data: " + line for line in re.findall(r"^DATA PROBLEM: .*$", text, re.M)]
    m = re.search(r"^DATA CHECK: (\d+) tables, problems: (\d+)\s*$", text, re.M)
    if not m:
        errors.append("data: no 'DATA CHECK: <n> tables, problems: <m>' line (crashed early?)")
        return errors
    tables, problems = int(m.group(1)), int(m.group(2))
    if problems:
        errors.append(f"data: {problems} problem(s) in assets/data")
    if tables == 0:
        errors.append("data: no table was found - assets/data is missing from the checkout")
    return errors


CHECKS = {"parse": check_parse, "tests": check_tests, "data": check_data}


def main(argv: list[str]) -> int:
    if len(argv) != 3 or argv[1] not in CHECKS:
        print(__doc__)
        return 2
    errors = CHECKS[argv[1]](read(argv[2]))
    for e in errors:
        print(f"::error::{e}")
    if not errors:
        print(f"OK: {argv[1]} log is clean")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
