# W1.3 - Build AAB + measure download size (Redmi Note 11)
# Godot 4.7.2 + bundletool 1.18.3. Debug-sign is enough for size (ASSET-OPT section 4).
# ASCII only: PowerShell 5.1 misreads UTF-8 without BOM.
param(
    [string]$GameDir = "D:\game",
    [string]$Godot = "C:/tools/godot/Godot_v4.7.2-stable_win64_console.exe",
    [string]$Bundletool = "D:\Android\bundletool.jar",
    [string]$Spec = "$PSScriptRoot\devicespec_redmi_note11.json",
    [string]$Preset = "Android"
)

$aab = Join-Path $GameDir "artifacts\release\MuaHeNamAy.aab"
$alog = "$PSScriptRoot\build_aab.log"

Write-Output "=== Godot export AAB (debug-sign) start ==="
& $Godot --headless --path $GameDir --export-debug $Preset "artifacts/release/MuaHeNamAy.aab" *>&1 | Tee-Object -FilePath $alog
if ($LASTEXITCODE -ne 0) { throw "Godot export FAIL (exit $LASTEXITCODE). See $alog" }

$item = Get-Item $aab
Write-Output ("AAB file: {0} = {1:N1} MB" -f $item.FullName, ($item.Length / 1MB))

Write-Output "=== bundletool build-apks (intermediate, deleted after) ==="
$apks = Join-Path $GameDir "artifacts\release\measure_step.apks"
if (Test-Path $apks) { Remove-Item $apks -Force }
& java -jar $Bundletool build-apks --bundle=$aab --output=$apks
if ($LASTEXITCODE -ne 0) { throw "bundletool build-apks FAIL (exit $LASTEXITCODE)" }

Write-Output "=== bundletool get-size total (Redmi Note 11: arm64-v8a, vi-VN, 409) ==="
& java -jar $Bundletool get-size total --apks=$apks --device-spec=$Spec
$sizeExit = $LASTEXITCODE
Remove-Item $apks -Force
Write-Output ("measure_step.apks deleted. disk free: {0:N1} GB" -f ((Get-PSDrive D).Free/1GB))
if ($sizeExit -ne 0) { throw "bundletool get-size FAIL (exit $sizeExit)" }
