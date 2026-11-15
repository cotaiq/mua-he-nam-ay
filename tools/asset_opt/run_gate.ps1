# W1.3 gate: ParseCheckAll + unit tests + boot smoke. ASCII only (PowerShell 5.1).
# Usage: powershell -File tools/asset_opt/run_gate.ps1 [-Tests 0]
# Judge is ci_check.py (log-based), never raw exit codes.
param(
    [string]$GameDir = "D:\game",
    [string]$Godot = "C:\tools\godot\Godot_v4.7.2-stable_win64_console.exe",
    [int]$RunTests = 1
)
Set-Location $GameDir
$fail = 0

Write-Output "=== 1/3 ParseCheckAll ==="
& $Godot --headless --path $GameDir --script res://tools/ParseCheckAll.gd > gate_parse.log 2>&1
python tools/ci/ci_check.py parse gate_parse.log
if ($LASTEXITCODE -ne 0) { $fail = 1; Write-Output "PARSE GATE FAIL" } else { Write-Output "parse ok" }

if ($RunTests -eq 1) {
    Write-Output "=== 2/3 unit tests (parallel shards) ==="
    python tools/test_parallel.py > gate_tests.log 2>&1
    python tools/ci/ci_check.py tests gate_tests.log
    if ($LASTEXITCODE -ne 0) { $fail = 1; Write-Output "TESTS GATE FAIL" } else { Write-Output "tests ok" }
} else {
    Write-Output "=== 2/3 tests SKIPPED (-Tests 0) ==="
}

Write-Output "=== 3/3 boot smoke ==="
& $Godot --headless --path $GameDir --script res://tools/asset_opt/boot_smoke.gd > gate_smoke.log 2>&1
if (Select-String -Path gate_smoke.log -Pattern "BOOT SMOKE OK" -Quiet) {
    Write-Output "smoke ok"
} else {
    $fail = 1; Write-Output "SMOKE GATE FAIL"; Get-Content gate_smoke.log -Tail 15
}

if ($fail -ne 0) { Write-Output "GATE: FAIL"; exit 1 } else { Write-Output "GATE: ALL GREEN"; exit 0 }
