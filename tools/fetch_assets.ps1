<#
.SYNOPSIS
    Tải asset của "Mùa Hè Năm Ấy" từ repo GitLab (bundle + manifest, không dùng LFS).

.DESCRIPTION
    Đọc manifest.json của tag asset (API GitLab, không cần clone repo asset), tải các
    pack còn thiếu vào %TEMP%, kiểm SHA-256 từng phần và của cả pack, giải nén vào
    assets/, rồi mới ghi assets/.asset-version.

    Chạy lại lần hai: tag khớp + mọi pack đã cài đúng sha256 + mọi thư mục gốc còn đủ
    => không tải byte nào, chỉ in "checksum OK" và thoát (idempotent).

.PARAMETER Tag
    Tag asset cần cài. Mặc định assets-v1.

.PARAMETER Packs
    Pack cần cài: base, world, audio. Mặc định cả ba.

.PARAMETER Force
    Tải và giải nén lại pack đã có, ghi đè cả file đang được git theo dõi (vẫn kiểm
    checksum). State của các pack khác trong .asset-version được giữ nguyên.

.PARAMETER Root
    Thư mục gốc của repo code (mặc định là thư mục cha của tools/).

.PARAMETER Token
    Token GitLab (scope read_api). Bỏ trống thì lấy $env:GITLAB_TOKEN, rồi tới
    credential git đã lưu cho host.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/fetch_assets.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/fetch_assets.ps1 -Tag assets-v1 -Packs base,world
    $env:GITLAB_TOKEN = 'glpat-...'; powershell -NoProfile -ExecutionPolicy Bypass -File tools/fetch_assets.ps1
#>
[CmdletBinding()]
param(
    [string]$Tag = 'assets-v1',
    [string[]]$Packs = @('base', 'world', 'audio'),
    [switch]$Force,
    [string]$Root,
    [string]$GitLabHost = 'git.thuongh.xyz',
    [string]$Repo = 'thuong.truong/mua-he-nam-ay-assets',
    [string]$Token,
    [switch]$KeepDownloads
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Write-Step([string]$Text) { Write-Host $Text }
function Fail([string]$Text) { Write-Host "FAIL: $Text" -ForegroundColor Red; exit 1 }

# $PSScriptRoot rỗng lúc bind tham số trên Windows PowerShell 5.1 -> tính ở đây
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
if (-not $Root) { Fail 'không xác định được thư mục repo, truyền -Root' }
$Root = (Resolve-Path $Root).Path

function Format-Size([double]$Bytes) {
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N1} MB' -f ($Bytes / 1MB)) }
    return ('{0:N0} KB' -f ($Bytes / 1KB))
}

function Get-Sha256([string]$Path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $stream = [System.IO.File]::OpenRead($Path)
    try { return ([System.BitConverter]::ToString($sha.ComputeHash($stream)) -replace '-', '').ToLower() }
    finally { $stream.Dispose(); $sha.Dispose() }
}

function Test-GitTracked([string]$RelativePath) {
    # true nếu đường dẫn (dạng assets/...) đang được git theo dõi trong $Root
    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    if (-not $git) { $git = Get-Command git -ErrorAction SilentlyContinue }
    if (-not $git) { return $false }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $null = & $git.Source -C $Root ls-files --error-unmatch -- $RelativePath 2>&1
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Resolve-Token {
    if ($Token) { return $Token }
    if ($env:GITLAB_TOKEN) { return $env:GITLAB_TOKEN }
    # credential đã lưu của git (Windows Credential Manager / credential.helper store)
    try {
        $probe = "protocol=https`nhost=$GitLabHost`n`n" | git credential fill 2>&1
        foreach ($line in @($probe)) {
            if ("$line" -match '^password=(.+)$') { return $Matches[1] }
        }
    } catch { }
    # glab đã đăng nhập sẵn cũng đủ
    $glab = Get-Command glab -ErrorAction SilentlyContinue
    if ($glab) {
        try {
            $t = (& $glab.Source config get token --host $GitLabHost 2>&1 | Out-String).Trim()
            if ($t -and $t -notmatch '^(error|no )') { return $t }
        } catch { }
    }
    return $null
}

$tokenValue = Resolve-Token
$projectApi = 'https://{0}/api/v4/projects/{1}' -f $GitLabHost, [uri]::EscapeDataString($Repo)
$downloadDir = Join-Path ([System.IO.Path]::GetTempPath()) ('mhna-assets-' + $Tag)
$assetsDir = Join-Path $Root 'assets'
$versionFile = Join-Path $assetsDir '.asset-version'

Write-Step "Mùa Hè Năm Ấy - tải asset $Tag từ $GitLabHost/$Repo"
Write-Step "  gốc repo : $Root"
if (-not $tokenValue) {
    Write-Step "  token    : không có (thử đọc ẩn danh - chỉ được nếu project public)"
} else {
    Write-Step "  token    : có (không in ra log)"
}

function Invoke-GitLabRaw([string]$FilePath, [string]$OutFile) {
    $url = '{0}/repository/files/{1}/raw?ref={2}' -f $projectApi, [uri]::EscapeDataString($FilePath), [uri]::EscapeDataString($Tag)
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $curlArgs = @('-sS', '-f', '-L', '--retry', '3', '--retry-delay', '2', '-o', $OutFile)
        if ($tokenValue) { $curlArgs += @('-H', "PRIVATE-TOKEN: $tokenValue") }
        $curlArgs += $url
        $out = & $curl.Source @curlArgs 2>&1
        if ($LASTEXITCODE -ne 0) {
            $code = ($out | Out-String).Trim()
            $hint = ''
            if ($code -match '404' -and -not $tokenValue) {
                $hint = "`n      project có thể là private: đặt `$env:GITLAB_TOKEN (scope read_api) hoặc chạy glab auth login"
            }
            Fail "tải $FilePath thất bại (curl exit $LASTEXITCODE): $code$hint`n      URL: $url"
        }
        return
    }
    $headers = @{}
    if ($tokenValue) { $headers['PRIVATE-TOKEN'] = $tokenValue }
    try {
        Invoke-WebRequest -Uri $url -Headers $headers -OutFile $OutFile -UseBasicParsing
    } catch {
        Fail "tải $FilePath thất bại: $($_.Exception.Message)`n      URL: $url"
    }
}

# ---------------------------------------------------------------- manifest
New-Item -ItemType Directory -Force -Path $downloadDir | Out-Null
$manifestPath = Join-Path $downloadDir 'manifest.json'
Write-Step "Đọc manifest ($Tag)..."
Invoke-GitLabRaw 'manifest.json' $manifestPath
try {
    $manifest = Get-Content $manifestPath -Raw -Encoding utf8 | ConvertFrom-Json
} catch {
    Fail "manifest.json của tag $Tag không phải JSON hợp lệ"
}
if (-not $manifest.packs) { Fail "manifest.json thiếu trường packs" }
Write-Step ("  {0}: {1} pack, {2} file, {3} nén" -f $manifest.version, $manifest.packs.Count, $manifest.total_files, (Format-Size $manifest.total_bytes))

$wanted = @()
foreach ($name in $Packs) {
    $pack = $manifest.packs | Where-Object { $_.name -eq $name }
    if (-not $pack) {
        $known = ($manifest.packs | ForEach-Object { $_.name }) -join ', '
        Fail "không có pack '$name' trong $Tag (có: $known)"
    }
    $wanted += $pack
}

# ---------------------------------------------------------------- trạng thái đã cài
# Luôn đọc state cũ (kể cả khi -Force) để pack khác không bị xoá khỏi .asset-version;
# -Force chỉ bỏ qua bước "đã cài đúng sha256, bỏ qua" bên dưới.
$installed = @{}
if (Test-Path $versionFile) {
    try {
        $state = Get-Content $versionFile -Raw -Encoding utf8 | ConvertFrom-Json
        if ($state.tag -eq $Tag -and $state.packs) {
            foreach ($p in $state.packs.PSObject.Properties) { $installed[$p.Name] = $p.Value }
        }
    } catch { $installed = @{} }
}

function Test-PackInstalled($Pack) {
    $rec = $installed[$Pack.name]
    if (-not $rec) { return $false }
    if ($rec.sha256 -ne $Pack.sha256) { return $false }
    foreach ($entry in $rec.entries) {
        if (-not (Test-Path (Join-Path $assetsDir $entry))) { return $false }
    }
    return $true
}

$todo = @()
foreach ($pack in $wanted) {
    if (-not $Force -and (Test-PackInstalled $pack)) {
        Write-Step ("  {0,-6} đã cài đúng sha256, bỏ qua" -f $pack.name)
    } else {
        $todo += $pack
    }
}

if ($todo.Count -eq 0) {
    Write-Step ("Đã có đủ asset cho {0} ({1})" -f $Tag, (($wanted | ForEach-Object { $_.name }) -join ', '))
    Write-Step 'checksum OK'
    exit 0
}

# ---------------------------------------------------------------- dung lượng
$need = 0
foreach ($pack in $todo) {
    $extract = [double]$pack.bytes * 1.3
    $need += [double]$pack.bytes + $extract
}
$drive = (Get-Item $Root).PSDrive
if ($drive -and $drive.Free -lt $need) {
    Fail ("cần khoảng {0} trống (tải + giải nén) nhưng ổ {1} chỉ còn {2}" -f (Format-Size $need), $drive.Name, (Format-Size $drive.Free))
}

$tar = Get-Command tar.exe -ErrorAction SilentlyContinue
if (-not $tar) { $tar = Get-Command tar -ErrorAction SilentlyContinue }
if (-not $tar) { Fail 'không thấy tar.exe (cần Windows 10 1803+ hoặc tar trong PATH)' }

# ---------------------------------------------------------------- tải + cài từng pack
$totalParts = 0
foreach ($pack in $todo) { $totalParts += $pack.parts.Count }
$partIndex = 0
$bytesDownloaded = 0
$swTotal = [System.Diagnostics.Stopwatch]::StartNew()

foreach ($pack in $todo) {
    Write-Step ("Pack {0} ({1}, {2} phần)..." -f $pack.name, (Format-Size $pack.bytes), $pack.parts.Count)
    $packFile = Join-Path $downloadDir $pack.file

    foreach ($part in $pack.parts) {
        $partIndex++
        $partName = Split-Path -Leaf $part.file
        $local = Join-Path $downloadDir $partName
        $label = '[{0}/{1}] {2} {3}' -f $partIndex, $totalParts, $pack.name, $partName

        $have = (Test-Path $local) -and ((Get-Item $local).Length -eq $part.bytes) -and ((Get-Sha256 $local) -eq $part.sha256)
        if ($have) {
            Write-Step ("  {0}  có sẵn, sha256 khớp" -f $label)
            continue
        }

        $attempt = 0
        while ($true) {
            $attempt++
            $t0 = Get-Date
            Invoke-GitLabRaw $part.file $local
            $secs = [math]::Max(((Get-Date) - $t0).TotalSeconds, 0.001)
            $size = (Get-Item $local).Length
            $got = Get-Sha256 $local
            if ($got -eq $part.sha256) {
                $bytesDownloaded += $size
                Write-Step ("  {0}  {1}  {2:N1} MB/s  sha256 khớp" -f $label, (Format-Size $size), ($size / 1MB / $secs))
                break
            }
            Remove-Item $local -Force
            if ($attempt -ge 2) { Fail "sha256 sai sau 2 lần tải: $($part.file)" }
            Write-Step ("  {0}  sha256 sai, tải lại" -f $label)
        }
    }

    # ghép các phần -> pack, kiểm sha256 của cả pack
    if (Test-Path $packFile) { Remove-Item $packFile -Force }
    $outStream = [System.IO.File]::Create($packFile)
    try {
        foreach ($part in $pack.parts) {
            $inStream = [System.IO.File]::OpenRead((Join-Path $downloadDir (Split-Path -Leaf $part.file)))
            try { $inStream.CopyTo($outStream, 1MB) } finally { $inStream.Dispose() }
        }
    } finally { $outStream.Dispose() }

    $packSha = Get-Sha256 $packFile
    if ($packSha -ne $pack.sha256) {
        Fail ("checksum pack sai: {0}`n      mong đợi {1}`n      nhận được {2}" -f $pack.file, $pack.sha256, $packSha)
    }
    Write-Step ("  checksum OK: {0} ({1})" -f $pack.file, $packSha)

    # giải nén vào thư mục tạm, đếm file, rồi mới move vào assets/
    $stage = Join-Path $downloadDir ('stage-' + $pack.name)
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    & $tar.Source -xzf $packFile -C $stage
    if ($LASTEXITCODE -ne 0) { Fail "tar giải nén $($pack.file) lỗi (exit $LASTEXITCODE)" }

    $stagedAssets = Join-Path $stage 'assets'
    if (-not (Test-Path $stagedAssets)) { Fail "$($pack.file) không có thư mục assets/ bên trong" }
    $stagedCount = (Get-ChildItem $stagedAssets -Recurse -File).Count
    if ($pack.files -and $stagedCount -ne [int]$pack.files) {
        Fail ("{0}: giải nén ra {1} file, manifest ghi {2} - không cài" -f $pack.file, $stagedCount, $pack.files)
    }

    New-Item -ItemType Directory -Force -Path $assetsDir | Out-Null
    $entries = @()
    foreach ($entry in (Get-ChildItem $stagedAssets)) {
        $entries += $entry.Name
        $target = Join-Path $assetsDir $entry.Name
        if (-not (Test-Path $target)) {
            Move-Item $entry.FullName $target
        } elseif ($entry.PSIsContainer) {
            $null = robocopy $entry.FullName $target /E /MOVE /NFL /NDL /NJH /NJS /NP
            if ($LASTEXITCODE -ge 8) { Fail "robocopy $($entry.Name) lỗi (exit $LASTEXITCODE)" }
        } else {
            # file lẻ đã có sẵn trong assets/ (vd places.json từ clone sạch):
            # file đang được git theo dõi thì KHÔNG ghi đè, trừ khi có -Force
            $rel = 'assets/' + $entry.Name
            if (-not $Force -and (Test-GitTracked $rel)) {
                Write-Step ("  giữ file tracked: {0} (dùng -Force để ghi đè)" -f $rel)
                Remove-Item $entry.FullName -Force
            } else {
                Copy-Item $entry.FullName $target -Force
                Remove-Item $entry.FullName -Force
            }
        }
    }
    Remove-Item $stage -Recurse -Force

    $installed[$pack.name] = [pscustomobject]@{ sha256 = $pack.sha256; files = [int]$pack.files; entries = $entries }
    $state = [pscustomobject]@{ tag = $Tag; updated = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ'); packs = $installed }
    ($state | ConvertTo-Json -Depth 6) | Set-Content -Path $versionFile -Encoding utf8
    Write-Step ("  đã cài {0} vào {1} ({2} file)" -f $pack.name, $assetsDir, $stagedCount)

    if (-not $KeepDownloads) {
        Remove-Item $packFile -Force -ErrorAction SilentlyContinue
        foreach ($part in $pack.parts) { Remove-Item (Join-Path $downloadDir (Split-Path -Leaf $part.file)) -Force -ErrorAction SilentlyContinue }
    }
}

# ---------------------------------------------------------------- kiểm lần cuối
foreach ($pack in $wanted) {
    if (-not (Test-PackInstalled $pack)) { Fail "sau khi cài, pack $($pack.name) vẫn không khớp $Tag" }
}
$swTotal.Stop()
Write-Step ''
Write-Step ("Đã cài {0} pack cho {1}: tải {2} trong {3:N0}s" -f $todo.Count, $Tag, (Format-Size $bytesDownloaded), $swTotal.Elapsed.TotalSeconds)
Write-Step 'checksum OK'
exit 0
