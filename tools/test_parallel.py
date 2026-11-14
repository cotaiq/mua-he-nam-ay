#!/usr/bin/env python3
"""Runs the unit tests in parallel: N headless Godot processes, each one a
shard of tests/run_tests.gd (--shard=i/n), then merges the results.

    python tools/test_parallel.py [workers] [-- --only=substring]

GODOT_BIN overrides the engine path. Exit code is non-zero if any shard failed.
"""
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.environ.get("GODOT_BIN", r"C:\tools\godot\Godot_v4.7.2-stable_win64_console.exe")


def run_shard(i: int, n: int, extra: list) -> tuple[int, str, float]:
    t0 = time.monotonic()
    cmd = [GODOT, "--headless", "--path", ROOT, "--script", "res://tests/run_tests.gd", "--", f"--shard={i}/{n}"] + extra
    out = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    return i, out.stdout + out.stderr, time.monotonic() - t0


def main() -> int:
    args = sys.argv[1:]
    extra = args[args.index("--") + 1:] if "--" in args else []
    workers = next((int(a) for a in args if a.isdigit()), 0)
    if not workers:
        workers = min(8, max(2, (os.cpu_count() or 4) // 2))

    t0 = time.monotonic()
    with ThreadPoolExecutor(max_workers=workers) as pool:
        results = list(pool.map(lambda i: run_shard(i, workers, extra), range(workers)))

    failed: list[str] = []
    total = 0
    skipped = 0
    slows: list[tuple[int, str]] = []
    for i, out, secs in sorted(results):
        m = re.search(r"TESTS (PASSED|FAILED): (\d+) run, (\d+) failed(?:, (\d+) skipped)?", out)
        if m is None:
            failed.append(f"shard {i}: no summary (crashed?)")
            print(f"--- shard {i} output ---\n{out[-3000:]}")
            continue
        total += int(m.group(2))
        skipped += int(m.group(4) or 0)
        failed += [line[5:] for line in out.splitlines() if line.startswith("FAIL ")]
        for line in out.splitlines():
            if line.startswith("SLOW "):
                sm = re.match(r"SLOW\s+(\d+) ms\s+(.*)", line)
                if sm:
                    slows.append((int(sm.group(1)), sm.group(2)))
        print(f"shard {i}: {m.group(2)} run, {m.group(3)} failed, {m.group(4) or 0} skipped, {secs:.0f}s")

    for f in failed:
        print("FAIL", f)
    print(f"TESTS {'PASSED' if not failed else 'FAILED'}: {total} run, {len(failed)} failed, "
          f"{skipped} skipped in {time.monotonic() - t0:.0f}s wall ({workers} shards)")
    for ms, name in sorted(slows, reverse=True)[:15]:
        print(f"SLOW {ms:6d} ms  {name}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
