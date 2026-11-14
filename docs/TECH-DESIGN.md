# TECH-DESIGN — Mùa Hè Năm Ấy — Giai đoạn A (phần còn lại) + B

| | |
|---|---|
| **Dự án** | Mùa Hè Năm Ấy — Godot 4.7.2 + GDScript, `D:\game` |
| **Tài liệu** | Technical Design cho giai đoạn A (phần còn lại) + B |
| **Phiên bản** | v1.0 |
| **Ngày** | 2026-11-14 |
| **Tác giả** | @Architect (Principal Solution Architect) |
| **Nguồn** | `docs/PRD.md` v1.0, `CLAUDE.md`, `README.md`, và **đọc trực tiếp code** ngày 2026-11-14 |
| **Trạng thái** | Chờ @SWE-Builder nhận việc. Tài liệu này **không** sửa code, không commit, không export |

> Mọi con số trong tài liệu này đo lại từ file, không lấy từ PRD hay trí nhớ. Chỗ nào PRD nói khác code thì ghi rõ ở §1.3 và §7 — đó là danh sách việc @ProductSpec phải sửa PRD, không phải chỗ để dev tự đoán.

---

## 0. Cách đọc tài liệu này

- **§1** là baseline đo lại + 12 điểm PRD lệch code. Đọc trước khi làm bất cứ việc gì.
- **§2** CI/CD: quyết định runner, cách đọc stdout, `ci.yml` bản nháp, và 3 việc phải làm trong code để CI có nghĩa.
- **§3** tách `SceneRebuilder.gd`: ranh giới module, 13 bước, quy ước giữ API.
- **§4** Album & Nhật ký: data model, save v5, handler, hook, contract cho UI.
- **§5** asset pack: cấu trúc, script tải, phát hiện thiếu.
- **§6** rủi ro, thứ tự thực hiện, ước lượng ngày.
- **§7** phụ lục: bảng lệch PRD ↔ code, câu hỏi cần chốt.

Quy ước số dòng: **"dòng code" = dòng không rỗng**. Đây là đúng quy ước PRD đang dùng (đo lại: 136.204 dòng code / 532 file, khớp chính xác §1.1 của PRD). Tổng dòng thô là 153.484.

---

## 1. Baseline đo lại (2026-11-14, @Architect)

### 1.1 Số liệu đo được

| Hạng mục | Giá trị | Cách đo |
|---|---|---|
| File `.gd` (trừ `.superpowers/`, `.godot/`, `artifacts/`) | **532** | `game/` 263, `tests/` 132, `tools/` 124, root 13 |
| Dòng code GDScript | **136.204** (thô 153.484) | `game/` 86.011, `tools/` 20.016, `tests/` 19.319 |
| File git track | **1.384** | `git ls-files \| wc -l` |
| File git track **dưới `assets/`** | **0** | `git ls-files assets` → rỗng |
| Commit | 3 (`81f76b6` baseline trên `main`) | `git log --oneline` |
| `git status` | 1 mục (`docs/PRD.md` đang sửa) | sạch ngoài PRD |
| `.git` | 781 MiB pack, 3 pack, 6 object rác | `git count-objects -vH` |
| `.godot/` (import cache) | **3.980 MB** / 5.732 file | không đưa vào git, không cache CI |
| `assets/` | **2.042,7 MB** / 3.626 file | |
| **Test chạy thật hôm nay** | **`TESTS PASSED: 1114 run, 0 failed`, 50,4 s, exit code 0** | `godot --headless --path . --script res://tests/run_tests.gd` |
| **ParseCheck chạy thật** | `PARSE CHECK done, failures: 0`, 6,5 s, exit 0 | `res://tools/ParseCheck.gd` |
| `SceneRebuilder.gd` | **4.967 dòng code / 5.605 thô / 216 KB**, 250+ hàm | |
| File lớn nhất trong `game/` | `Transit.gd` **1.507 dòng code** (1.643 thô) | **đã vượt ngưỡng S3** |
| Kế tiếp | `Enemy.gd` 1.496 · `Railway.gd` 1.465 · `Bicycle.gd` 1.459 · `Cave.gd` 1.439 · `WorldTown.gd` 1.437 · `Vehicles.gd` 1.396 | |

### 1.2 Ba sự thật quyết định thiết kế

**(a) Exit code không đáng tin theo *cả hai* chiều.** Hôm nay runner trả **0** dù có leak (9 RID, 365 ObjectDB, 17 resource "leaked at exit"), trong khi PRD/team memory ghi **1**. Nghĩa là: không được `if: failure()` cũng không được "exit 0 là xanh". **Stdout là thẩm phán duy nhất.** Xem §2.3.

**(b) `ParseCheck.gd` hiện chỉ kiểm 46/532 file.** `tools/ParseCheck.gd:6` chỉ đi qua `res://SceneRebuilder.gd` và `res://game/world/` — mà `DirAccess.get_files_at()` **không đệ quy**, nên chỉ 45 file phẳng trong `game/world/`. Nó in `PARSE FAIL` và `PARSE CHECK done, failures: N`, **không bao giờ in `SCRIPT ERROR`**. Vì vậy AC-02.2 ("đỏ khi output ParseCheck chứa `SCRIPT ERROR`") **không thể đạt** với công cụ hiện tại: grep một chuỗi không tồn tại luôn trả rỗng → CI xanh giả. Phải viết `tools/ParseCheckAll.gd` (§2.8).

**(c) Test chỉ cần ~1,5 MB dữ liệu, không cần 2 GB asset — nhưng 17 suite, không phải 1.** Bản trước ghi "trừ đúng một suite" là **sai**: đo lại 14/11/2026, **17 suite** đọc asset thật lúc chạy (audio manifest, world binary, mesh) và nằm trong `tests/needs_assets.txt` — 141 test. Trên clone **không** có `assets/` (đúng trạng thái CI): **973 run + 141 skipped = 1.114, 0 failed**; `run_tests.gd` in `SKIP <path> (assets absent)` cho từng suite, và `tools/ci/ci_check.py` **đỏ** nếu `run + skipped ≠ 1.114`, nên một suite không thể biến mất âm thầm. Cũng sai nốt câu "không script nào `preload("res://assets/...")`": `GhostVisual.gd` từng preload texture và làm đỏ cổng parse trên checkout không asset — đã đổi sang `load()` khi dùng (`cbe188b`). Đưa `assets/data/`, `assets/cave2/`, `assets/places.json`, `assets/world/*.json` vào git (§5.1) là đủ cho 973 test còn lại — điều kiện để CI trên `ubuntu-latest` khả thi trong < 10 phút.

### 1.3 PRD lệch code — 12 điểm

| # | PRD nói | Code thật | Ảnh hưởng | Xử lý |
|---|---|---|---|---|
| **C1** | AC-02.2: ParseCheck in `SCRIPT ERROR` | `tools/ParseCheck.gd:19` in `PARSE CHECK done, failures: N`; không có chuỗi `SCRIPT ERROR`; chỉ quét 46/532 file | CI xanh giả | Viết `tools/ParseCheckAll.gd`; sửa AC thành "0 `PARSE FAIL`, `failures: 0`, và quét đủ ≥ 532 file" |
| **C2** | R6: exit code **1** dù pass | Đo hôm nay: exit **0** (có leak). `tests/run_tests.gd:74` gọi `quit(0 if failed.is_empty() else 1)` | Thiết kế CI dựa trên exit code sẽ sai cả hai chiều | §2.3: chỉ đọc stdout; không dùng `exit code` làm điều kiện |
| **C3** | AC-03.1: "không file `.gd` nào trong `game/` > 1.500 dòng" | `game/world/Transit.gd` = **1.507**. Và `SceneRebuilder.gd` nằm ở **root**, không thuộc `game/` — tiêu chí không phủ chính file cần tách | S3 không đạt dù tách xong SceneRebuilder | Đổi phạm vi: "mọi `.gd` ngoài `.superpowers/`, kể cả root"; thêm bước 13 tách `Transit.gd` |
| **C4** | AC-05.4: id album phải có trong `items.json` | **`assets/data/items.json` không tồn tại.** Bảng item nằm trong code: `game/life/shops/Items.gd` `const DATA` | Test "problems() rỗng" không viết được như PRD | Kiểm bằng `Items.has(id)` (DataStore đã preload `Items` sẵn, `DataStore.gd:8`) |
| **C5** | W2.1: nhóm "tem mùa" | `season/stamps` chỉ là **một số nguyên** (`CoreState.gd:32`); không có id tem. `season/id` được khai báo nhưng **không nơi nào ghi** (grep 0 hit ngoài default) | Không có gì để sưu tập | §4.1: tem = 6 mùa trong `seasons.json`, ghi `profile/album/tem/<season_id>`; thêm action ghi `season/id` |
| **C6** | W2.8: hook "bắt côn trùng", "hái hoa" | **Không có hệ thống côn trùng** (grep `chuon_chuon`, `cao_cao`, `con_trung`, `bat_de` = 0 hit). Hoa chỉ có 2 thảo dược (`linh_chi`, `lan_rung`); bướm là 4 màu trang trí tại 6 điểm cố định (`SceneRebuilder.gd:3490-3510`), không có id, không tương tác | 2/5 nhóm album gần như rỗng | §4.1: "Côn trùng" = **nhìn thấy** 4 bướm + đom đóm (5 mục, không thêm cơ chế bắt); "Hoa & cây" = 2 thảo dược + 4 cây vườn + 1 quả = 7 mục |
| **C7** | §1.1: "Album 7/24" (ví dụ AC-05.2) | Cá chỉ có **5 loài** (`FishingRules.SPECIES`) | Ví dụ trong AC sai, dễ thành KPI ảo | Sửa AC: hiện `đã gặp / tổng thật của nhóm` |
| **C8** | §4.2 tái dùng "`records`" | **Không có `records`** trong CoreState. Kỷ lục nằm rải: `profile/flags/archery/<id>`, `race_records` (top-level save), `summits`, `profile/flags/chests/*` | Thiết kế "đọc records" không tồn tại | §4.4: album đọc thẳng `profile/album`, không phụ thuộc `records` |
| **C9** | AC-03.3: sau tách vẫn `1114 run` | `tests/core/test_save_v4.gd:9` khẳng định `SaveGame.VERSION == 4`. Lên v5 **buộc** sửa test này (+ test mới) | Con số 1.114 sẽ tăng | Đổi ngưỡng thành **"không giảm"** (`min_tests.txt`), không phải "bằng đúng" |
| **C10** | W1.1: đưa `assets/data/`, `assets/places.json`, `assets/world/*.json` vào git | `.gitignore` chặn cả `/assets/`; hiện **0 file** dưới `assets/` được track | Clone sạch không có quest/item/season → game không chạy | §5.1: un-ignore 4 đường dẫn dữ liệu (1,5 MB) |
| **C11** | AC-01.4: file track ≤ 100 MB | Đúng, nhưng GitHub Release **giới hạn 2 GiB/file**; `assets/` 2.042 MB sau nén có thể vượt | Pack 1 file có thể không upload được | §5.2: **2 pack** (`core` ~730 MB, `hd` ~1,26 GB) |
| **C12** | §1.4 R7: `.superpowers/sdd/base/` giữ 11 bản `SceneRebuilder.gd` | Đúng, và tệ hơn: bản mới nhất ở đó là **5.639 dòng** (dài hơn bản thật 5.605) | Sửa nhầm bản | Xoá `docs/superpowers`-nhánh `sdd/base` trong W1.5; `.superpowers/` đã gitignore nên không ảnh hưởng repo |

Ngoài ra, log baseline có `ERROR: PuzzleRules: puzzles.json khoa_so/thuong lacks 'false_clues'` — đây là **test âm cố ý** (`tests/core/test_data_store.gd:46` truyền bảng thiếu khoá). Không phải bug, nhưng nó chứng minh: CI **không được** đỏ vì bất kỳ dòng `ERROR:` nào (§2.3).

---

## 2. CI/CD (W1.3)

### 2.1 Quyết định: `ubuntu-latest` + Godot 4.7.2 headless

| Phương án | Ưu | Nhược | Chọn? |
|---|---|---|---|
| **ubuntu-latest + Godot Linux headless** | Rẻ nhất (phút ×1), I/O nhanh, không cần GPU, cache binary 60 MB, **bắt được lỗi phân biệt hoa/thường của đường dẫn** (NTFS không bắt) | Khác OS dev; phải tải engine | ✅ |
| windows-latest | Giống máy dev | Phút ×2, chậm hơn, runner 4 core; **che lỗi case-sensitive** | ❌ |
| Self-hosted trên máy dev | Có sẵn 2 GB asset, nhanh | Máy phải bật; không phải CI thật; bảo mật PR từ fork | ❌ |
| Chỉ chạy `tests/core` trên CI | Nhanh | Không đạt AC-02.3 (đủ 1.114) | ❌ |

**Rủi ro của lựa chọn Linux:** lần chạy đầu có thể đỏ vì `preload("res://Game/...")` sai hoa/thường — đó là **bug thật** đang bị Windows che. Xử lý: chạy CI trên `main` trước, nếu đỏ chỉ vì đường dẫn thì sửa trong **một commit riêng** `fix: path case for linux ci`, không trộn vào PR khác.

**Engine:** `Godot_v4.7.2-stable_linux.x86_64.zip` từ GitHub Releases của Godot, **pin SHA-256 trong workflow** (không dùng `latest`). Không dùng image cộng đồng (không kiểm chứng được).

### 2.2 Cái gì chạy trong CI

| Bước | Lệnh | Thời gian đo/ước | Bắt được gì |
|---|---|---|---|
| 1. Guard git | `git ls-files android .superpowers artifacts` rỗng; không file track > 100 MB | < 2 s | R2, E13 |
| 2. Parse toàn bộ | `godot --headless --path . --script res://tools/ParseCheckAll.gd` | ~15–25 s (532 file) | script không compile |
| 3. Unit test | `godot --headless --path . --script res://tests/run_tests.gd` | 50 s (máy dev) → ~2–3 phút (runner 2 core) | hồi quy logic |
| 4. Đọc log | `python3 tools/ci/ci_check.py parse.log tests.log` | < 1 s | **thẩm phán duy nhất** |
| 5. Artifact | upload `parse.log`, `tests.log` | ~1 s | điều tra khi đỏ |

Không chạy trong CI: `VerifyGame` (25 phút, cần GPU — Q3 đã chốt), `--import` đầy đủ (chỉ cần nếu một suite load `.tscn`; xem 2.5), export APK (W1.3 không gồm), `git gc`.

### 2.3 Cách đọc stdout — và tại sao không tin exit code

Ba luật, theo thứ tự:

1. **Không có dòng kết luận = đỏ.** Thiếu `PARSE CHECK ALL done, failures: 0` hoặc `TESTS PASSED: <n> run, 0 failed` → job đỏ (kể cả exit 0). Đây là lưới bắt crash im lặng và bắt trường hợp runner bị kill giữa đường.
2. **Chỉ đỏ theo token cụ thể**, không theo `ERROR:` chung: `^PARSE FAIL `, `^FAIL `, `^TESTS FAILED`, `SCRIPT ERROR`. Lý do: baseline có `ERROR: ...` hợp lệ (test âm, leak RID, "String formatting error" của một suite) — xem §1.3.
3. **Số test không được giảm.** Đọc `n` trong `TESTS PASSED: n run, 0 failed`, so với `.github/ci/min_tests.txt` (bắt đầu `1114`). Ai thêm test thì tăng file này trong cùng PR.

Exit code vẫn được **ghi vào log** (`echo "exit=$?"`), nhưng không dùng làm điều kiện — vì hôm nay nó là 0 dù có leak, và PRD lại ghi 1. Ghi lại để lịch sử thấy nó đổi lúc nào.

**Bản nháp `tools/ci/ci_check.py`** (SWE viết, ~60 dòng):

```python
#!/usr/bin/env python3
"""The CI's only judge: the logs, never the exit codes."""
import re, sys, pathlib

BAD = [
    (re.compile(r"^PARSE FAIL ", re.M), "a script did not parse"),
    (re.compile(r"^FAIL ", re.M), "a test failed"),
    (re.compile(r"^TESTS FAILED", re.M), "the runner reported failures"),
    (re.compile(r"SCRIPT ERROR", re.M), "a script error at runtime"),
]
PARSE_OK = re.compile(r"^PARSE CHECK ALL done, failures: 0$", re.M)
TESTS_OK = re.compile(r"^TESTS PASSED: (\d+) run, 0 failed$", re.M)

def main(parse_path: str, tests_path: str) -> int:
    parse = pathlib.Path(parse_path).read_text("utf-8", "replace")
    tests = pathlib.Path(tests_path).read_text("utf-8", "replace")
    floor = int(pathlib.Path(".github/ci/min_tests.txt").read_text().strip())
    errors = []
    for text, where in ((parse, "parse"), (tests, "tests")):
        for rx, why in BAD:
            if rx.search(text):
                errors.append(f"{where}: {why}  [{rx.pattern}]")
    if not PARSE_OK.search(parse):
        errors.append("parse: no 'PARSE CHECK ALL done, failures: 0' line (crashed early?)")
    m = TESTS_OK.search(tests)
    if not m:
        errors.append("tests: no 'TESTS PASSED: <n> run, 0 failed' line")
    elif int(m.group(1)) < floor:
        errors.append(f"tests: {m.group(1)} ran, the floor is {floor}")
    for e in errors:
        print(f"::error::{e}")
    if not errors:
        print(f"OK: parse clean, {m.group(1)} tests passed")
    return 1 if errors else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2]))
```

### 2.4 Cache

| Thứ | Cache? | Lý do |
|---|---|---|
| Godot binary (~60 MB) | ✅ `actions/cache`, key = version + sha | tải lại mỗi lần là 20–40 s vô ích |
| `.godot/` import cache | ❌ | **3.980 MB** đo được; upload/download còn chậm hơn import lại. Và nó gắn với asset 2 GB mà CI không có |
| `~/.cache/godot` shader cache | ❌ | headless không dùng |

### 2.5 Ngưỡng thời gian

- Job `timeout-minutes: 12` (trần cứng), bước test `timeout-minutes: 8`.
- Đo thật trên máy dev: parse 6,5 s (46 file) → ước 20 s cho 532 file; test 50,4 s serial. Runner GitHub 2 core chậm hơn ~2–3× → **ước 3–4 phút tổng**, dư địa dưới 10 phút.
- Nếu sau này vượt 8 phút: dùng `python tools/test_parallel.py 3` (đã có, `--shard=i/n`) — **không** cần viết gì mới.
- Bước `--import`: chỉ thêm nếu lần chạy đầu cho thấy có suite cần `.tscn`/`.glb` đã import. Cách kiểm: chạy CI một lần không có bước này; nếu log có `Failed loading resource` thì thêm `godot --headless --import` (timeout 3 phút). **Không** thêm trước khi có bằng chứng — import 2 GB là 2–4 phút không cần thiết.

### 2.6 Khi nào chặn merge

| Điều kiện | Cơ chế |
|---|---|
| Job `check` xanh | Branch protection trên `main`: *Require status checks to pass*, chỉ `check` |
| Không push thẳng `main` | *Require a pull request before merging*; 1 approval (hiện là 1 người + bot, nên approval có thể là @Architect review) |
| PR tách file | Mỗi PR **đúng một bước** trong §3.4; PR trộn 2 bước bị trả lại |
| Vùng nhạy cảm | `CODEOWNERS`: `SceneRebuilder.gd`, `game/scene/`, `game/core/`, `assets/data/` → review bắt buộc |
| `VerifyGame` | **Không** phải check của CI. Chạy tay ở các mốc §3.4, log lưu `artifacts/verify/<ngày>-<bước>.log` |
| PR từ fork | Workflow dùng `pull_request` (không `pull_request_target`), không secret → an toàn |

### 2.7 `.github/workflows/ci.yml` — bản nháp (KHÔNG tạo file thật trong giai đoạn này)

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true

env:
  GODOT_VERSION: "4.7.2"
  # sha256 của Godot_v4.7.2-stable_linux.x86_64.zip — điền 1 lần, không đổi
  GODOT_SHA256: "0000000000000000000000000000000000000000000000000000000000000000"

jobs:
  check:
    name: parse + unit tests
    runs-on: ubuntu-latest
    timeout-minutes: 12
    steps:
      - uses: actions/checkout@v4

      - name: Cache the engine
        id: godot
        uses: actions/cache@v4
        with:
          path: ~/godot
          key: godot-${{ env.GODOT_VERSION }}-linux-x86_64

      - name: Download Godot ${{ env.GODOT_VERSION }}
        if: steps.godot.outputs.cache-hit != 'true'
        run: |
          set -euo pipefail
          curl -fsSLo /tmp/godot.zip \
            "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip"
          echo "${GODOT_SHA256}  /tmp/godot.zip" | sha256sum -c -
          mkdir -p "$HOME/godot"
          unzip -q /tmp/godot.zip -d "$HOME/godot"
          chmod +x "$HOME/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64"

      - name: Guards (nothing generated is tracked)
        run: |
          set -euo pipefail
          if [ -n "$(git ls-files android .superpowers artifacts)" ]; then
            echo "::error::generated output is tracked"; exit 1
          fi
          big=$(git ls-files -z | xargs -0 stat -c '%s' | awk '$1 > 104857600' | wc -l)
          if [ "$big" -ne 0 ]; then echo "::error::a tracked file is over 100 MB"; exit 1; fi

      - name: Parse check (every script)
        run: |
          set +e
          "$HOME/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64" \
            --headless --path . --script res://tools/ParseCheckAll.gd > parse.log 2>&1
          echo "exit=$?" >> parse.log

      - name: Unit tests
        run: |
          set +e
          "$HOME/godot/Godot_v${GODOT_VERSION}-stable_linux.x86_64" \
            --headless --path . --script res://tests/run_tests.gd > tests.log 2>&1
          echo "exit=$?" >> tests.log

      - name: Read the logs (stdout is the truth, not the exit code)
        run: python3 tools/ci/ci_check.py parse.log tests.log

      - name: Keep the logs
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: logs-${{ github.run_id }}
          path: |
            parse.log
            tests.log
          retention-days: 14
```

### 2.8 Ba việc phải làm trong code để CI có nghĩa

Đây là phần **thuộc W1.3**, không phải "nice to have":

**(1) `tools/ParseCheckAll.gd` (mới, ~40 dòng)** — đệ quy `res://game`, `res://tests`, `res://tools`, `res://shaders` (chỉ `.gd`), cộng 13 script ở root; `load()` từng file, đếm `can_instantiate()`; in từng lỗi `PARSE FAIL <path>`; kết thúc `PARSE CHECK ALL done, <n> files, failures: <k>` và `quit(1 if k else 0)`. **Giữ `ParseCheck.gd` cũ** cho vòng lặp nhanh của dev, nhưng CI chỉ dùng bản `All`.
Điều kiện đạt: `n >= 532` (chính nó in ra `n`, nên CI kiểm được cả "quét đủ").

**(2) `tools/ci/ci_check.py`** — §2.3.

**(3) `.github/ci/min_tests.txt`** — `1114` hôm nay; mỗi PR thêm test phải tăng số này.

Kèm theo (thuộc W1.1, làm trước CI): un-ignore dữ liệu trong `.gitignore` (§5.1), để clone sạch có `assets/data` và `assets/cave2` — nếu không, suite `test_secret_cave_bake` đỏ ngay từ commit đầu.

---

## 3. Tách `SceneRebuilder.gd` (W1.4)

### 3.1 Vì sao không tách kiểu "chia đôi file"

`SceneRebuilder.gd` không phải một file nhiều chức năng rời rạc. Nó là **object `game` dùng chung**: hơn 40 file khác đọc/ghi field của nó (`game.player`, `game.cam_yaw`, `game.service`, `game.season`, `game.notify_teleport()`, `game._ground_height()`, `game.give_item()`, `game._toast()`…). Đo được:

- `cam_yaw` / `cam_pitch` / `cam_distance` / `cam_debug` được **12 file trong `tools/`** (CheckTerrain, CheckCave, CheckGround, CheckRats, CheckWolves, CheckWorld, ProbeFeet, ProbeWalk, ProbeArena, ProbeNav…), `VerifyGame.gd:272` và `GameHUD.gd:760,797` đọc/ghi.
- `_ground_height`, `_walk_ground`, `_toast`, `_prompt`, `give_item`, `award_xp` được gọi từ khắp `game/`.
- `new_day` là signal công khai, 6 hệ thống nối vào.

Vì vậy mọi cách "tách" làm **đổi chỗ state** đều phá API. GDScript lại không có `partial class`. Kết luận:

> **Di chuyển hành vi, giữ nguyên state công khai tại `SceneRebuilder`.**
> Mỗi module là `RefCounted` với `setup(game)`, giữ state **riêng tư** của nó, và đọc/ghi state công khai **qua `game`**. `SceneRebuilder` giữ một hàm forwarder 1–3 dòng cho mỗi entry point cũ.

Đây đúng là pattern đã có trong dự án cho subsystem mới (`Bicycle.setup(self)`, `Wind.setup(self)`, `Fishing.setup(self)`), chỉ khác là các module này **không sở hữu** state công khai.

### 3.2 Ranh giới module

Tất cả nằm trong `game/scene/` (thư mục mới, phẳng, không chia con — 13 file là vừa đủ đọc).

| # | File | Nội dung (hàm gốc trong `SceneRebuilder.gd`) | Dòng gốc | Dòng code ước |
|---|---|---|---|---|
| 1 | `SceneGround.gd` | `_meadow_bump`, `_raw_terrain`, `_terrain_height`, `_floor_height`, `_manor_ground`, `_ground_height`, `_animal_ground`, `_walk_ground`, `_sea_level/_sea_surface/_sea_depth`, `_world_bounds/_apply_world_bounds`, `_world_load_guard`, `_try_step_up` | 670–690, 1315–1397, 4381–4466 | ~230 |
| 2 | `SceneTravel.gd` | `_quick_travel`, `_free_landing`, `notify_teleport`, `respawn_point`, `respawn_is_camp`, `home_point` | 691–844 | ~150 |
| 3 | `SceneDay.gd` | `_core_day_check`, `_on_core_events`, `fruit_regrow_check`, `fruit_picked_indices`, `_quests_new_day`, `_bike_new_day`, `_cave2_first_entry`, `_herb_regrow_check` | 1556–1580, 2124–2156, 3716–3768, 5040–5046 | ~150 |
| 4 | `SceneActivities.gd` | `_nearest_station`, `_spawn_props`, `_begin_activity`, `_end_activity`, `_act_in_activity`, `_update_activity` | 1856–2118 | ~260 |
| 5 | `SceneLife.gd` | `_collect_actors`, `_create_npc_state`, `_create_car_state`, `_follow_points`, `_update_life` | 3141–3435 | ~295 |
| 6 | `SceneAmbience.gd` | `_unlit_material`, `_lit_material`, `_respawn_leaf`, `_build_ambience`, `_spawn_ghost`, `_update_ambience` | 3438–3658 | ~220 |
| 7 | `SceneWorld.gd` | `_read_manifest`, `_create_environment`, `_create_lights`, `_add_terrain`, `_world_setup`, `_clip_flat_plane_to_core`, `_add_assets`, `_add_instance_groups`, `_add_colliders`, `_instantiate_asset`, `_load_packed`, `_asset_by_id`, `_restore_vertex_colors`, `_apply_transform`, `_transform_from_matrix`, `_vector3/_quaternion/_color`, trail helpers, `_move_gate_post` | 931–1313, 1139–1180, 2406–2436 | ~600 |
| 8 | `ScenePlayer.gd` | `_setup_player`, `_build_kame`, `_wing_mesh`, `_build_wings`, `_player_anim`, `_player_anim_still`, `_idle_variety`, `_animate_character`, `_update_player`, `_toggle_fly`, `_land_from_flight`, `_update_kame`, `_fire_kame`, `_kame_vfx_spawn`, `_kame_palms` | 2157–2405, 2437–2498, 2499–2677 | ~520 |
| 9 | `SceneInteract.gd` | `register_interactable`, `_interactable_priority`, `_interact`, `_interact_run`, `_pickup`, `_greet_nearest`, `_npc_dodge`, `_nearest_person`, bind shop clerks / shop lights / face clerk / shop open / `open_shop_def` | 2792–3140 | ~330 |
| 10 | `SceneInput.gd` | `_ui_menu_active`, `_capture_mouse`, `_release_mouse`, `_unhandled_input`, `_input`, `_turn_camera`, `_handle_action_keys`, `_stick_swing` | 3897–4140, 2678–2791 | ~320 |
| 11 | `SceneSystems.gd` | các wrapper mỏng: farm, affinity, jobs, summits, herbs, bike, races, cave, treasure, pouch, ground cover, foot IK, wolves, npc life, bridges/manor, `_place_e_dist` | 4735–5605 | ~650 |
| 12 | `SceneHud.gd` | `_build_hud`, `_toast`, `_set_time`, `_add_world_labels`, `_make_world_label`, `_mount_signs`, `_update_world_labels`, `_prompt` | 3660–3715, 3769–3896 | ~240 |
| 13 | `SceneCamera.gd` | `_create_camera`, `_update_camera`, `_update_camera_fp`, toàn bộ boom collision (`_cam_*`), FP body/viewmodel (`_fp_*`), `_update_fov`, `_cam_fade_globals` | 947–963, 4140–4735 | ~540 |

**Còn lại ở `SceneRebuilder.gd`:** field công khai (~230 dòng khai báo), `_ready` (~120), `_physics_process`/`_process` (~120), `_setup_combat` (wiring, ~100), forwarder (~60). **Ước 650–750 dòng code — dưới ngưỡng 1.500 một khoảng an toàn.**

Quy ước đặt tên:
- File: `game/scene/Scene<Domain>.gd`, `extends RefCounted`, **không** `class_name` (giữ đúng quy ước `game/core/`).
- Entry point công khai của module: tên gốc, không prefix (`func update_camera(delta: float)`), gọi qua `game.cam.update_camera(delta)` — nhưng xem 3.3: `SceneRebuilder` vẫn giữ hàm cùng tên.
- Hàm nội bộ: giữ nguyên `_snake_case` như cũ, không đổi tên trong lúc di chuyển (đổi tên làm diff không còn "move-only").
- Biến thành viên riêng tư chuyển vào module; biến công khai **ở lại** `SceneRebuilder`.

### 3.3 Cách giữ API công khai không đổi

Ba luật, kiểm được bằng máy:

1. **Mọi symbol trong danh sách đóng băng vẫn thuộc `SceneRebuilder`.** Danh sách (đọc từ code, không phải nhớ):
   `player, player_visual, player_rig, camera, sun, environment_settings, realism, stats, skills, combat, enemies, service, core, clock, inventory, season, scene_root, scene_data, new_day (signal), minute, night, elapsed, heading_angle, cam_yaw, cam_pitch, cam_distance, cam_angle, cam_debug, overview, dragging, mouse_captured, free_cam, movement_locked, home_id, home, fishing, archery, bike, races, cave, treasure, herbs, summits, wolf_pack, npc_life, school, farming, givers, elder, friends, quest_tracker, story_runner, transit, world_town, railway, wind, anim_lod, node con `"HUD"`, give_item, use_item, award_xp, save_now, notify_teleport, respawn_point, respawn_is_camp, home_point, equip, register_interactable, aff_name, aff_greet_line, aff_prompt_label, aff_give, aff_shop_discount, jobs_force, jobs_state, _toast, _prompt, _ground_height, _walk_ground, _aff_day, _ui_menu_active, set_cam_angle, toggle_camera, aim_source, _school_* / _archery_* / _cave_* (camera override), fruit_regrow_check, fruit_picked_indices, _shader_warm, apply_player_gender`.
2. **Test đóng băng API chạy trước khi tách:** `tests/test_scene_api.gd` — `load("res://SceneRebuilder.gd")`, đọc `get_script_method_list()` + `get_script_property_list()`, khẳng định từng tên trong danh sách còn đó. File test này được thêm ở **bước 0**, trước mọi lần di chuyển, và chạy trong 1.114 test. Đây là thứ biến "không đổi API" từ lời hứa thành điều kiện đỏ/xanh.
3. **Forwarder, không phải alias:** `func _update_camera(delta: float) -> void: cam.update_camera(delta)`. Không có logic trong forwarder. Nếu một hàm cần 2 module (ví dụ `_physics_process` gọi cả player và ground), logic điều phối ở lại `SceneRebuilder` — nó chính là "orchestrator", đúng vai.

### 3.4 Thứ tự 13 bước (mỗi bước 1 commit, mỗi bước phải xanh)

Nguyên tắc thứ tự: **ít phụ thuộc trước, nhiều phụ thuộc sau**; camera cuối cùng vì nó đụng nhiều override nhất; `Transit` tách riêng vì nó là file khác.

| Bước | Việc | Vì sao ở đây | Cổng kiểm |
|---|---|---|---|
| **0** | `git tag pre-split`; thêm `tests/test_scene_api.gd` + `tools/ParseCheckAll.gd` + `tools/ci/ci_check.py`; commit | Có lưới an toàn trước khi di chuyển | parse all + 1.114 test xanh |
| **1** | `SceneGround.gd` | Hàm thuần, không node, không signal — rủi ro gần 0 | parse + test |
| **2** | `SceneTravel.gd` | Chỉ dùng `player` + `camera`; 6 caller | parse + test |
| **3** | `SceneDay.gd` | Signal `new_day` giữ nguyên chỗ nối; chỉ chuyển thân hàm | parse + test |
| **4** | `SceneActivities.gd` | Khép kín trong `stations`/`activity` | parse + test |
| **5** | `SceneLife.gd` + `SceneAmbience.gd` (2 commit) | Cùng nhóm "vòng đời NPC/không khí", không đụng camera | parse + test |
| **6** | `SceneWorld.gd` | Nhiều `add_child` lúc `_ready` — **giữ nguyên thứ tự gọi trong `_ready`**, chỉ đổi chỗ thân hàm | parse + test + **VerifyGame** |
| **7** | `ScenePlayer.gd` | Player rig + Kame VFX; `PlayerController` gọi `game.*` nên không đổi | parse + test |
| **8** | `SceneInteract.gd` | Shop/interact/pickup; `_interact_run` là chuỗi if dài, dễ sửa nhầm → review kỹ | parse + test |
| **9** | `SceneInput.gd` | Input + `_ui_menu_active` (đụng panel mới của B) | parse + test + **VerifyGame** |
| **10** | `SceneSystems.gd` | 15 wrapper mỏng; cơ hội rà lại thứ tự `setup` | parse + test + **VerifyGame** |
| **11** | `SceneHud.gd` | `_toast`/`_prompt` bị gọi từ khắp nơi; forwarder phải đúng chữ ký | parse + test |
| **12** | `SceneCamera.gd` | Nặng nhất: FP + boom + 14 file tools đọc `cam_*` | parse + test + **VerifyGame** + `tools/CheckTerrain.gd` nếu chạy được |
| **13** | Tách `game/world/Transit.gd` 1.507 → `Transit.gd` (đường, cầu, làn) + `TransitRoutes.gd` (tuyến, bến, giá vé, xe) | Để S3 thật sự đạt | parse + test + **VerifyGame** |

**Về AC-03.4 ("VerifyGame mỗi bước"):** 13 × 25 phút = 5,4 giờ GPU cho thay đổi *chỉ di chuyển code*. Đề xuất: VerifyGame ở **bước 0, 6, 9, 10, 12, 13 và cuối workstream** (7 lần). Lý do: 4 bước đầu là hàm thuần/khép kín, test đã phủ; các bước 6/9/10/12/13 là nơi thứ tự khởi tạo và camera thật sự đổi chỗ. **@ProductSpec cần chấp thuận điểm này** — nếu không, phải cộng 2 ngày GPU vào lịch.

### 3.5 Luật diff: "chỉ di chuyển"

Mỗi PR tách file phải thoả:
- `git diff --color-moved=zebra` — toàn bộ dòng bị xoá phải hiện là "moved" (xanh), không phải "removed" (đỏ).
- Không đổi biểu thức, không đổi thứ tự câu lệnh, không "tiện tay" sửa bug, không format lại.
- Không đổi chữ ký hàm, không đổi tên biến.
- `git diff --stat` của `SceneRebuilder.gd`: chỉ xoá dòng + thêm forwarder.
- Nếu một bước buộc phải đổi logic (ví dụ vòng lặp cần `game.` trước tên hàm), ghi rõ trong PR description dòng nào và vì sao; nếu quá 10 dòng, **dừng bước đó**, chia nhỏ hơn.

Rollback: mỗi bước là 1 commit độc lập → `git revert <sha>` là đủ. Không squash các bước.

### 3.6 S3 — ngưỡng và cách đo

- Ngưỡng: **1.500 dòng code** (không rỗng), áp cho **mọi** `.gd` ngoài `.superpowers/`, `.godot/`, `artifacts/` — **kể cả root** (vì `SceneRebuilder.gd` ở root).
- Đo bằng script, không bằng mắt: `tools/ci/max_lines.py` (10 dòng) in file > ngưỡng và exit 1; thêm vào CI sau bước 13 (không thêm trước, vì baseline đang đỏ ở `Transit.gd`).
- Sau bước 13, các file sát ngưỡng còn lại: `Enemy.gd` 1.496, `Railway.gd` 1.465, `Bicycle.gd` 1.459, `Cave.gd` 1.439, `WorldTown.gd` 1.437. **Không tách trong giai đoạn này** — nhưng ghi vào §6 là "nợ đã biết": lần sau ai sửa 5 file này mà làm tăng dòng thì phải tách trước.

---

## 4. Album & Nhật ký (W2)

### 4.1 Nguồn dữ liệu thật của 5 nhóm

Nguyên tắc: **album không tạo nội dung mới, nó đặt tên cho thứ đã có.** Bảng dưới là toàn bộ những gì code hiện có thể cấp id.

| Nhóm (`group`) | Nguồn thật | Số mục | Cách ghi (`how`) | Hook |
|---|---|---|---|---|
| `ca` — Cá | `FishingRules.SPECIES` (5): `ca_ro`, `ca_diec`, `ca_tre`, `ca_chep`, `ca_loc` | **5** | `catch` | `game/life/activities/Fishing.gd:571` `_land_fish()`, sau khi `give_item` trả > 0 |
| `hoa` — Hoa & cây | Thảo dược `linh_chi`, `lan_rung` (`Herbs.interact`, `game/mountain/Herbs.gd:760`) + cây vườn `lua`, `rau_muong`, `cai`, `bi_ngo` (`Farming` harvest, `game/life/farm/Farming.gd:248-258`) + quả `xoai` (`_pick_fruit`, `SceneRebuilder.gd:1839`) | **7** | `pick` / `grow` | 3 điểm hook như trên |
| `trung` — Côn trùng | **Không có hệ thống.** 4 bướm màu (`#f2d06b`, `#e8a7c0`, `#f4efe0`, `#9fc7e8`, `SceneRebuilder.gd:3490`) tại 6 điểm + đom đóm ban đêm (`firefly_group`) | **5** | `see` (nhìn thấy, không bắt) | `SceneAmbience._update_ambience`: khoảng cách < 3 m → `album_see` một lần/ngày/loài |
| `hang` — Vật phẩm hang | 6 material (`materials.json`) + 2 trang (`dinh_than`, `quat_ba_tieu`) | **8** | `obtain` | `ChestActions._try` (đã có events) + `_herb_pickup` |
| `tem` — Tem | 6 mùa trong `assets/data/seasons.json` `rotation` | **6** | `stamp` | lần đầu `season/stamps` tăng trong một mùa → `album_see("tem", <season_id>)` |

Tổng **31 mục**. Con số này là thật, không phải 24/nhóm như ví dụ trong PRD (C7).

**Ba quyết định nội dung cần @ProductSpec xác nhận** (không chặn kỹ thuật, nhưng đổi số mục):
1. **Côn trùng = "nhìn thấy"**, không thêm cơ chế bắt. Nếu muốn "bắt" thì phải làm một mini-activity mới → ra khỏi phạm vi B (PRD §4.3 đã loại mini-game).
2. **Tem = tem mùa** (6 tem, một tem/mùa), không phải tem sưu tầm rời. Vì `season/stamps` hiện chỉ là bộ đếm (C5).
3. **Không có nhóm "ảnh chụp"** (PRD A5 đã nghi ngờ) — không có chế độ chụp ảnh trong code.

### 4.2 `assets/data/album.json` — schema

```json
{
  "version": 1,
  "groups": [
    {"id": "ca",    "name": "Cá",           "hint": "ao làng, kênh, thác nước"},
    {"id": "hoa",   "name": "Hoa & cây",    "hint": "vườn nhà, vách núi, ven suối"},
    {"id": "trung", "name": "Côn trùng",    "hint": "bụi rậm ban ngày, bờ nước ban đêm"},
    {"id": "hang",  "name": "Vật phẩm hang","hint": "Hang Bí Mật sau thác"},
    {"id": "tem",   "name": "Tem",          "hint": "mỗi mùa một con tem"}
  ],
  "entries": [
    {"id": "ca_ro", "group": "ca", "name": "item:ca_ro", "tier": "thuong",
     "hint": "ao làng, cả ngày", "how": "catch", "art": "ca/ca_ro"},
    {"id": "linh_chi", "group": "hoa", "name": "item:linh_chi", "tier": "hiem",
     "hint": "vách đá cao trên núi", "how": "pick", "art": "hoa/linh_chi"},
    {"id": "buom_vang", "group": "trung", "name": "literal:Bướm vàng", "tier": "thuong",
     "hint": "ven suối, ban ngày", "how": "see", "art": "trung/buom_vang"},
    {"id": "da_mau", "group": "hang", "name": "material:da_mau", "tier": "thuong",
     "hint": "hòm trong hang", "how": "obtain", "art": "hang/da_mau"},
    {"id": "mua_he", "group": "tem", "name": "literal:Tem mùa hè", "tier": "tot",
     "hint": "mùa hè", "how": "stamp", "art": "tem/mua_he"}
  ]
}
```

Luật dữ liệu (kiểm bằng `AlbumRules.problems()` + `DataStore.problems()`):
- `name` có tiền tố: `item:<id>` → `Items.has(id)`; `material:<id>` → `materials.json`; `literal:<text>` → dùng nguyên văn. **Không** lặp tên tiếng Việt ở hai nơi (C4: không có `items.json`).
- `group` phải có trong `groups`; `id` duy nhất toàn cục; `how` ∈ `catch|pick|grow|see|obtain|stamp`.
- `art` là **khoá tương đối** (không phải đường dẫn), UI tự ghép `res://assets/album/<art>.png`; thiếu file → UI vẽ ô mờ (không crash, E9).
- `tier` dùng đúng 5 bậc của `rarity.json` (`thuong|tot|hiem|quy|huyen_thoai`) để tái dùng màu.

### 4.3 `game/core/AlbumRules.gd` — thuần, không scene

```gdscript
static func groups(album: Dictionary) -> Array                 # [{id, name, hint}]
static func entries(album: Dictionary, group: String) -> Array # đã sắp theo tier rồi id
static func entry_for(album: Dictionary, group: String, id: String) -> Dictionary  # {} nếu lạ
static func seen(state, group: String, id: String) -> Dictionary                   # {} nếu chưa
static func completion(album: Dictionary, state, group := "") -> Dictionary        # {seen, total, permille}
static func problems(album: Dictionary, items_has: Callable, materials: Dictionary) -> Array[String]
```

- `state` là `CoreState` (có `get_at`) **hoặc** Dictionary — nhận cả hai để test không cần service. Dùng `_get(state, path)` nội bộ.
- `completion` với `total == 0` trả `{seen: 0, total: 0, permille: 0}` — **không chia cho 0** (E11).
- Không đọc file, không `randi()`, không node. Test headless thuần.

### 4.4 State v5

Thêm vào `CoreState.default_data()` (dưới `profile`):

```gdscript
"album": {"v": 1, "seen": {}},            # seen: {"<group>/<id>": {"d": 812, "p": "ao làng"}}
"diary": {"v": 1, "days": [], "pend": {"d": -1, "marks": {}, "best": {}}},
"season_log": {"last": "", "seasons": {}}, # seasons: {"<season_id>": {...tổng kết...}}
```

- `seen` dùng **khoá phẳng `group/id`** (một tầng), không lồng 3 tầng: `set_at("profile/album/seen/ca/ca_ro", …)` vẫn chạy, nhưng khoá phẳng làm `_merge` và JSON diff dễ đọc hơn, và tránh đụng giới hạn "daily counters phẳng" trong CONTRACTS.
- `days`: mảng ≤ 30 phần tử, cũ nhất trước, mỗi phần tử `{d: int, t: "<template id>", a: {…tham số…}}`. **Chỉ chứa id + tham số**, không chứa câu tiếng Việt đã ghép → đổi câu chữ về sau không cần migrate save (AC-07.4).
- `pend`: bộ đếm của **hôm nay**, reset ở `diary_roll`. `marks` là `{key: int}`; `best` là `{key: string}` (ví dụ con cá nặng nhất hôm nay).

`LocalService.WRITABLE` (`game/core/LocalService.gd:15`) phải thêm **3 prefix**: `"profile/album/"`, `"profile/diary/"`, `"profile/season_log/"`. Thiếu một cái là handler trả `bad_path` và cả request bị từ chối — đây là lỗi dễ nhất của W2, ghi vào checklist review.

### 4.5 Handler — contract

`game/core/actions/AlbumActions.gd`, đăng ký trong `SceneRebuilder._setup_combat()` cạnh các action khác (`SceneRebuilder.gd:593-604`):

**`album_see {group, id, place?}`**
- Đọc: `AlbumRules.entry_for(...)`, `svc.day()`.
- Lạ/thiếu → `{ok: false, error: "unknown_entry"}`, **không** ghi state, không crash (E1, AC-06.5).
- Đã có → `{ok: true, events: [], first: false}` — **không** toast, **không** đổi `d` (E2, AC-06.4).
- Lần đầu → events: `Events.put("profile/album/seen/<group>/<id>", {d: day, p: place})`, `Events.add("profile/diary/pend/marks/album_new", 1)`, `Events.toast("Đã ghi vào bộ sưu tập: <tên>")`; trả thêm `first: true`.
- `place` do client gửi, **chỉ để hiển thị** — không dùng để quyết định gì (CONTRACTS: "không lấy tiến trình từ params"). Cắt tối đa 40 ký tự.

**`diary_note {key, n?}`**
- `key` phải có trong `diary.json` `marks`; `n` mặc định 1, clamp 1..99. Lạ → `bad_key`.
- Ghi `Events.add("profile/diary/pend/marks/<key>", n)`; nếu `pend.d != svc.day()` thì handler trả thêm `Events.put("profile/diary/pend", {d: day, marks: {<key>: n}, best: {}})` **trước** lệnh add — thứ tự event quan trọng, ghi rõ trong handler.
- Không toast (im lặng theo thiết kế; nhật ký là chuyện "sáng mai mới đọc").

**`diary_roll {}`**
- Nếu `pend.d < 0` hoặc `pend.d == svc.day()` → không làm gì (E5: gọi 2 lần liền không sinh 2 dòng).
- Ngược lại: `DiaryRules.compose(pend, table, rng)` → `{}` (ngày không có gì) hoặc `{t, a}`; có thì `Events.put("profile/diary/days", days + [entry])` (cắt còn 30, AC-07.3) và `Events.put("profile/diary/pend", {d: day, marks: {}, best: {}})`.
- Gọi từ `SceneDay._core_day_check` **sau** `new_day.emit()` — để mọi hệ thống kịp ghi note của ngày cũ trước khi chốt sổ. Chính xác: `await service.request("diary_roll")` trong một hàm `_diary_roll_async()` gọi bằng `call_deferred` (CONTRACTS: listener không được gọi `request` lồng trong `request`).

**`season_roll {id, name, day}?`** (một lần khi đổi mùa)
- Nếu `profile/season_log/last == id` → no-op. Ngược lại: chốt mùa cũ (nếu có) từ `season_log/seasons/<last>` + `daily`? Không: số liệu mùa phải cộng dồn trong lúc chơi, nên `season_log/seasons/<id>` được **cập nhật dần** bởi `album_see`/`diary_note` (mỗi lần +1 vào `season_log/seasons/<current>/<key>`), và `season_roll` chỉ đổi `last` + tạo bản ghi mới. Đơn giản hơn "đếm lại lúc chốt" và không cần lưu lịch sử daily.
- Ghi `season/id` = `id` (đây là chỗ **duy nhất** trong repo ghi khoá này — C5).

**`DiaryRules.gd`** (thuần): `compose(pend, table, rng) -> Dictionary`, `problems(table) -> Array[String]`. Luật chọn mẫu: mẫu có `need` thoả hết (`marks[key] >= n`), chọn mẫu có `priority` cao nhất; hoà thì `SeededRng.rng(["diary", seed, day]).randi_range(0, n-1)`. Không mẫu nào thoả → `{}` (AC-07.2: ngày trống thì không có dòng).

`assets/data/diary.json`:

```json
{
  "version": 1,
  "marks": {
    "quest_done": {"name": "việc xong"},
    "chest":      {"name": "hòm mở"},
    "album_new":  {"name": "mục mới"},
    "fish":       {"name": "cá câu được"},
    "race_win":   {"name": "cuộc đua thắng"}
  },
  "templates": [
    {"id": "diary_quests", "priority": 30, "need": {"quest_done": 2},
     "text": "Hôm nay con làm xong {quest_done} việc của làng."},
    {"id": "diary_chest", "priority": 40, "need": {"chest": 1},
     "text": "Con mở được {chest} cái hòm trong hang."},
    {"id": "diary_album", "priority": 20, "need": {"album_new": 1},
     "text": "Bộ sưu tập có thêm {album_new} mục mới."},
    {"id": "diary_quiet", "priority": 0, "need": {},
     "text": "Một ngày yên ả ở làng."}
  ]
}
```

`diary_quiet` là mẫu "nền" — nhưng **không** được chọn khi `pend.marks` rỗng, nếu không sẽ phạm AC-07.2. Luật: mẫu có `need == {}` chỉ dùng khi `marks` có ít nhất một khoá > 0 (ngày có chuyện nhưng không mẫu nào khớp). Ghi rõ trong `DiaryRules.compose` + test.

### 4.6 Hook — 5 nguồn, vị trí chính xác

| Nguồn | File:dòng | Chèn gì |
|---|---|---|
| Câu cá | `game/life/activities/Fishing.gd:571` `_land_fish()`, ngay sau `added > 0` | `_album_see("ca", species, spot_label)` (một hàm nhỏ trên `game`, gọi `service.request` qua `call_deferred`) |
| Hái thảo dược | `game/mountain/Herbs.gd:760` `interact()`, sau `added > 0` | `_album_see("hoa", id, "vách núi")` |
| Thu hoạch vườn | `game/life/farm/Farming.gd:248-258` | `_album_see("hoa", crop, "vườn nhà")` |
| Mở hòm hang | `game/core/actions/ChestActions.gd` `_try()` — **trong handler**, không ở scene | `Events.put("profile/album/seen/hang/<id>", …)` cho từng material/trang vừa nhận |
| Tem mùa | `AlbumActions` khi thấy `season/stamps` tăng (hoặc `season_roll`) | `album_see("tem", season_id)` nội bộ, cùng request |

Hai điểm cần nói rõ:
- **Chest là ngoại lệ có lý do:** hook nằm trong handler vì handler đã biết chính xác vật phẩm nào rơi ra (LootRules), và ghi album trong cùng một request = nguyên tử, không cần scene đoán. Đây vẫn tuân CONTRACTS ("mọi thay đổi có giá trị qua service").
- **`_album_see` trên `game`** là một hàm 6 dòng: `if service == null: return` + `call_deferred("_album_see_async", …)`. Không `await` trong `_land_fish` (đang giữa animation). Test của Fishing không được đổi hành vi khi `service == null` (nhiều test dựng `Fishing` với stub game) — **điều kiện bắt buộc**: hook phải no-op an toàn khi không có service.

### 4.7 Save v5 + migration

```gdscript
# game/SaveGame.gd
const VERSION := 5

static func _migrate_v4(parsed: Dictionary) -> void:
    parsed["v"] = 5
    # không thêm gì: CoreState.upgrade() điền profile/album, profile/diary,
    # profile/season_log từ default_data() khi apply().
```

Điểm mấu chốt: **migration dữ liệu đã có sẵn cơ chế**. `CoreState.upgrade()` → `_merge(default, save)` (`game/core/CoreState.gd:66-80`) điền mọi khoá thiếu và **giữ container mặc định khi kiểu sai** (`elif into.has(k) and (into[k] is Dictionary or into[k] is Array) and typeof(v) != typeof(into[k]): pass`). Nghĩa là:
- Save v4 thiếu `album` → có `{}` (E6 ✅).
- Save v5 bị sửa tay, `album` là chuỗi → giữ `{}` mặc định, không crash (E7 ✅).
- Không mất xu/cấp/vật phẩm/nhiệm vụ: `_merge` không xoá gì (AC-08.1 ✅).

Vì vậy `SaveGame._migrate_v4` chỉ là **cổng phiên bản**, và test phải chứng minh điều đó thay vì tin.

Test `tests/core/test_save_v5.gd` (thay `test_save_v4.gd`):
- `VERSION == 5` (sửa dòng 9 của file cũ — C9).
- v4 đầy đủ → v5, `profile/album/seen` là Dictionary rỗng, `xu`/`quests`/`story` giữ nguyên.
- v4 thiếu `profile` → vẫn ra `profile/album`.
- v5 round-trip qua `collect`/`apply` với stub game (như `test_save_v4.gd` đang làm).
- v5 có `album` là chuỗi → `upgrade` giữ `{}`, `problems()` không nổ.
- file rác → `.bak`, `read()` trả `{}` (giữ hành vi cũ).

### 4.8 Contract dữ liệu cho UI (6 tab: 5 nhóm sưu tầm + Nhật ký; "Tổng kết mùa" là nút ở chân rail, không phải tab)

UI **không** đọc `CoreState` trực tiếp và **không** tự ghép câu. Một hàm thuần cấp model:

```gdscript
# game/ui/AlbumModel.gd (thuần, test headless được)
static func build(state, album: Dictionary, diary: Dictionary, seasons: Dictionary, day: int) -> Dictionary
```

Trả về:

```
{
  "tabs": [
    {"id": "ca", "name": "Cá", "seen": 3, "total": 5, "permille": 600,
     "entries": [
       {"id": "ca_ro", "name": "Cá rô", "seen": true,  "day": 812, "place": "ao làng",
        "hint": "", "art": "ca/ca_ro", "tier": "thuong"},
       {"id": "ca_loc", "name": "", "seen": false, "day": 0, "place": "",
        "hint": "kênh, thác nước", "art": "", "tier": "hiem"}
     ]}
  ],
  "diary": [{"d": 812, "text": "Hôm nay con làm xong 2 việc của làng."}],   # mới nhất trước
  "season": {"id": "mua_he", "name": "Mùa hè năm ấy", "day": 12, "length": 35,
             "quests": 4, "xu": 320, "album_new": 6, "prev": {...} | {}}
}
```

Luật:
- **Mục chưa gặp: `name` rỗng** — UI không được lộ tên (AC-05.3). Tên thật không được gửi xuống UI, để không ai "lỡ" hiển thị.
- `diary.text` đã ghép sẵn từ `days[i].t` + `a` + `diary.json`; UI chỉ vẽ chữ. `d` để UI ghi "Ngày 812" hoặc đổi sang ngày/tháng của mùa.
- `season.prev` là bản chốt của mùa trước (nếu có) cho trang tổng kết.
- Hàm này là **hợp đồng với @UI-Designer**: đổi cấu trúc phải sửa test `tests/ui/test_album_model.gd` trước.

`AlbumPanel.gd` (SWE viết, UI-Designer định hình): `Control` full-rect, `process_mode = ALWAYS`, `get_tree().paused = true` như `JournalPanel.open()`; đóng bằng `Esc`/`J`; **không mở** khi `game._ui_menu_active()` đã true (E4, AC-05.6) — kiểm trong `GameHUD.open_album()` trước khi `new()`.
Mở từ Sổ tay: `JournalPanel` giữ tab "Bộ sưu tập" hiện có (vật liệu) và thêm một nút "Mở Album" cuối tab → gọi `hud.open_album()`. Lý do: không phá tab đang có (nó là chỗ xem vật liệu, khác mục đích), và Album cần chỗ rộng cho lưới ảnh.

### 4.9 Trang tổng kết mùa

- Sinh khi `season_roll` phát hiện `season/id` đổi (được gọi ở `SceneDay._core_day_check` mỗi `new_day`).
- Vì `clock.season_info()` tính theo **ngày thật (00:00)**, còn `new_day` chạy lúc **6:00**, mùa mới có thể được ghi nhận trễ tối đa 6 giờ. Chấp nhận: ghi rõ trong tài liệu, không thêm timer riêng (một nguồn thời gian duy nhất cho "ngày" là `core_day_index`, đúng CONTRACTS).
- Số liệu: `quests` (đếm `quest_event` done trong mùa — cộng dồn trong `season_log/seasons/<id>/quests`), `xu` (chênh lệch `inventory.coins` đầu/cuối mùa — cộng dồn theo từng lần `coins_gained`), `album_new` (đếm `album_see` first=true trong mùa), `best` (cá nặng nhất, hạng đua tốt nhất — lấy từ `profile/flags/archery`, `race_records` khi build model, không lưu lại).
- Trang mở từ Album (tab thứ 6 hoặc nút "Tổng kết mùa" ở header) — quyết định của UI-Designer; model đã có sẵn `season`.

### 4.10 Test plan cho W2

| File | Nội dung | Số test ước |
|---|---|---|
| `tests/core/test_album_rules.gd` | entry_for/seen/completion 0/50/100%, id lạ, total=0, problems() với bảng hỏng | ~10 |
| `tests/core/test_album_actions.gd` | album_see lần 1/lần 2/lạ; bad_path guard; diary_note + roll 3 ngày (có/không/có); gọi roll 2 lần; days cắt 30; season_roll đổi mùa 1 lần | ~12 |
| `tests/core/test_diary_rules.gd` | compose: mẫu ưu tiên, ngày trống → {}, marks rỗng + mẫu nền → {}, câu ghép đúng tham số, seed tất định | ~8 |
| `tests/core/test_save_v5.gd` | §4.7 | ~6 |
| `tests/ui/test_album_model.gd` | 6 tab, tên ẩn khi chưa gặp, permille, diary mới nhất trước, season.prev | ~6 |
| `tests/test_album_panel.gd` | mở/đóng, không mở khi đang hội thoại/puzzle (AC-05.6), Esc | ~4 |
| `tests/test_data_store.gd` (sửa) | thêm `album` + `diary` vào `problems()` | +2 |

Tổng **~48 test mới** → `min_tests.txt` từ 1114 lên ~1162 ở cuối B.

---

## 5. Asset pack

### 5.1 Phân loại file — cái gì vào đâu

| Nhóm | Đường dẫn | Dung lượng | Đi đâu | Vì sao |
|---|---|---|---|---|
| Source | `game/`, `tests/`, `tools/`, `shaders/`, `ui/`, `*.gd` root, `Main.tscn`, `project.godot`, `export_presets.cfg` | ~30 MB | **git** (đã có) | |
| **Nội dung (data)** | `assets/data/**` (25 file), `assets/places.json`, `assets/world/*.json` (3 file, 428 KB) | **~0,55 MB** | **git (thêm)** | quest/item/season/album là *nội dung*, phải review được trong PR; hiện **0 file** dưới `assets/` được track (C10) |
| **Bake nhỏ, test cần** | `assets/cave2/**` (2 file) | **0,9 MB** | **git (thêm)** | `tests/cave2/test_secret_cave_bake.gd` đọc trực tiếp; không có nó CI đỏ |
| Bake lớn | `assets/scene.json` (51 MB), `assets/terrain.glb`, `assets/world/*.res` | ~350 MB | **pack core** | sinh bởi `gen_world.py` |
| Model/texture/audio | `assets/models`, `textures`, `props`, `mountains`, `map`, `ui`, `audio` | ~340 MB | **pack core** | |
| Nhân vật + Meshy + thirdparty | `assets/characters` (422), `assets/meshy` (414), `assets/thirdparty` (425) | ~1,26 GB | **pack hd** | |
| Sinh tại máy | `.godot/` (3,98 GB), `android/build` (8,5 GB), `artifacts/`, `baked/`, `video/out` | — | **không đâu cả** | `.gitignore` đã chặn |

`.gitignore` phải đổi từ `/assets/` thành:

```gitignore
/assets/*
!/assets/data/
!/assets/cave2/
!/assets/places.json
!/assets/world/
/assets/world/*
!/assets/world/*.json
```

(Lưu ý: `!` chỉ có tác dụng khi thư mục cha không bị loại; dùng `/assets/*` + các `!` như trên là đúng thứ tự.)

### 5.2 Cấu trúc phát hành

GitHub Release **giới hạn 2 GiB/file** (C11) → **hai pack**, không một:

```
Release: assets-v1  (tag trên repo, không phải release của game)
├── assets-pack-v1-core.zip      ~730 MB   (world, models, textures, props, mountains, map, ui, audio, scene.json, terrain)
├── assets-pack-v1-core.zip.sha256
├── assets-pack-v1-hd.zip        ~1,26 GB  (characters, meshy, thirdparty)
├── assets-pack-v1-hd.zip.sha256
└── assets-pack-v1.json          manifest
```

`assets-pack-v1.json`:

```json
{
  "version": 1,
  "git_commit": "81f76b6",
  "built_at": "2026-11-16",
  "parts": [
    {"file": "assets-pack-v1-core.zip", "bytes": 765432100, "sha256": "…",
     "covers": ["assets/world/", "assets/models/", "assets/scene.json", "…"]},
    {"file": "assets-pack-v1-hd.zip", "bytes": 1320000000, "sha256": "…",
     "covers": ["assets/characters/", "assets/meshy/", "assets/thirdparty/"]}
  ],
  "excluded_in_git": ["assets/data/", "assets/cave2/", "assets/places.json", "assets/world/*.json"],
  "total_files": 3626
}
```

Luật build (script `tools/build_assets_pack.py`, SWE viết):
- Zip **giữ nguyên đường dẫn tương đối** từ gốc repo (`assets/...`) → giải nén vào gốc là xong.
- **Không** nén lại nội dung đã nén (`.glb`, `.res`, `.png`, `.ogg`): dùng `zipfile.ZIP_STORED` cho các đuôi đó, `ZIP_DEFLATED` cho `.json`/`.bin`/`.import` → nhanh hơn nhiều và pack gần bằng tổng dung lượng.
- **Không** đưa `.godot/`, `*.import` của thư mục bị loại, file rác `nul`.
- Ghi `assets/pack.json` vào repo **và** vào zip: `{"pack": 1, "git_commit": "…"}` để game cảnh báo lệch phiên bản.

### 5.3 Script tải + checksum

`tools/fetch_assets.ps1` (Windows, đường chính) và `tools/fetch_assets.sh` (CI/Linux):

```
fetch_assets.ps1 [-Part core|hd|all] [-Force] [-Verify]
```

Hành vi (cả hai bản phải giống nhau):
1. Đọc `assets/pack.json` trong repo → biết cần pack nào, `git_commit` nào.
2. Nếu `assets/scene.json` tồn tại và `-Force` không có → in "đã có asset (bỏ qua, dùng -Force để tải lại)" và thoát 0.
3. Tải `assets-pack-v1.json` → kiểm `version` khớp `assets/pack.json`; lệch → cảnh báo, vẫn cho tải (dev có thể đang ở nhánh mới).
4. Với mỗi part: tải `.zip` (theo `-Part`) → `sha256` so với manifest → sai thì xoá và báo lỗi rõ ("checksum mismatch: tải lại"), **không** giải nén.
5. Giải nén vào gốc repo, **không ghi đè** file đã có nếu không `-Force` (để `assets/data` trong git không bị pack cũ ghi đè).
6. In tổng kết: `N file, X MB, 0 lỗi` hoặc danh sách file thiếu.
7. `-Verify`: chỉ kiểm tra (không tải), in danh sách thiếu — dùng trong CI/onboarding.

Dùng `curl`/`Invoke-WebRequest` có resume (`-C -`), không cần thư viện ngoài. Không lưu token, không dùng API riêng tư (repo public).

### 5.4 Game phát hiện asset thiếu

`game/AssetGuard.gd` (mới, ~60 dòng), gọi ở **dòng đầu** `SceneRebuilder._ready()`, trước `_read_manifest()`:

- Danh sách bắt buộc (không phải toàn bộ 3.626 file — kiểm nhanh): `assets/scene.json`, `assets/terrain.glb`, `assets/models/` (≥ 1 file), `assets/characters/` (≥ 1), `assets/audio/` (≥ 1), `assets/data/` (≥ 20 file), `assets/places.json`, `assets/world/transit.json`.
- Có thiếu:
  - **Chế độ có cửa sổ:** hiện panel toàn màn hình (dùng `RpgMenuFrame` + `UiKit` cho đồng bộ): "Thiếu bộ tài nguyên của game" + danh sách 5 file thiếu đầu tiên + lệnh cần chạy (`powershell -File tools/fetch_assets.ps1`) + nút "Thoát". **Không** vào game nửa vời (hiện tại `push_error` rồi `return` giữa `_ready` → game chạy với cảnh rỗng, khó hiểu).
  - **Headless/`--script`:** in `ASSETS MISSING: <n> first=<path>` rồi `quit(2)`. Mã 2 tách khỏi 1 (test fail) để tooling phân biệt.
- Có `assets/pack.json` nhưng `git_commit` khác HEAD: chỉ `push_warning("ASSET PACK: built for <sha>, repo is <sha>")`, **không** chặn (dev hay đổi nhánh).
- Không được ảnh hưởng test: test không dựng `SceneRebuilder`, nên `AssetGuard` không chạy trong suite. Nếu có test nào dựng, guard phải có `if OS.has_feature("editor") or "--fresh" in args: return` — kiểm bằng grep trước khi merge.

### 5.5 CI và asset

- CI **không** tải pack 2 GB. Nó chỉ cần `assets/data`, `assets/cave2` (đã vào git) + `assets/places.json`, `assets/world/*.json`.
- Nếu sau này có suite cần asset thật: tải **riêng part core** vào cache, không tải hd.
- Job `assets` (tùy chọn, chạy khi tag): build 2 zip + manifest, upload Release — **không** chạy trên mỗi PR (2 GB × mỗi push là lãng phí).

---

## 6. Rủi ro kỹ thuật, thứ tự thực hiện, ước lượng

### 6.1 Rủi ro

| Mã | Rủi ro | Xác suất | Tác động | Giảm thiểu |
|---|---|---|---|---|
| **T1** | CI xanh giả vì đọc sai stdout (C1/C2) | Cao nếu làm ẩu | Cao | `ci_check.py` là cổng duy nhất; test nó bằng 4 log giả (pass, parse fail, test fail, log rỗng) trước khi bật branch protection |
| **T2** | CI đỏ vì Linux phân biệt hoa/thường | TB | TB | Chạy trên `main` trước; sửa path trong commit riêng |
| **T3** | Tách file làm đổi thứ tự khởi tạo (`_ready`) | TB | **Cao** (game chạy nhưng sai) | Bước 0 có `test_scene_api`; `_ready` **không** bị di chuyển — chỉ thân hàm; VerifyGame ở bước 6/9/10/12 |
| **T4** | `SceneRebuilder` vẫn > 1.500 sau khi tách vì state quá nhiều | TB | TB | Di chuyển luôn state **riêng tư** vào module; nếu vẫn > 1.200, tách `SceneSystems.gd` thành 2 (farm/affinity/jobs và bike/races/cave/treasure) |
| **T5** | `Transit.gd` tách ra làm hỏng đường/bến | TB | Cao (VerifyGame 25 phút mới thấy) | Tách theo ranh giới đã có (`_build_*` vs tuyến/bến/giá); chạy `tools/CaptureTraffic.gd` + `CaptureTrainTrip.gd` như AC phụ |
| **T6** | Save v5 làm hỏng save thật | Thấp | **Rất cao** | `CoreState._merge` đã an toàn; test v4 đầy đủ/thiếu khoá/rác; `.bak` đã có sẵn (`_keep_unreadable`); **không** đổi khoá cũ, chỉ thêm |
| **T7** | `WRITABLE` thiếu prefix → mọi request album trả `bad_path` | **Cao** (dễ quên) | TB | Test `test_album_actions` khẳng định `ok: true` lần đầu; checklist review |
| **T8** | Hook album làm hỏng Fishing/Herbs khi không có service (test) | TB | TB | Hook no-op khi `service == null`; test Fishing hiện có phải xanh mà không sửa |
| **T9** | Nhật ký ghi 2 dòng/ngày (E5) | TB | TB | `diary_roll` idempotent theo `pend.d`; test gọi 2 lần |
| **T10** | Album thành "danh sách chết" (G4) | TB | TB | Chấp nhận trong giai đoạn này; nhưng `completion` + toast "mục mới" + tổng kết mùa là 3 điểm chạm tối thiểu. Phần thưởng hoàn thành bộ **chưa** làm (spec §4 có, PRD không đưa vào W2) — ghi là nợ |
| **T11** | Pack vượt 2 GiB/file | TB | TB | 2 part (5.2); đo dung lượng sau khi build trước khi upload |
| **T12** | `.godot` 3,98 GB làm onboarding/clone chậm | Chắc chắn | Thấp | Không cache, không track; tài liệu ghi rõ "lần đầu mở project sẽ import 5–10 phút" |

### 6.2 Phụ thuộc công việc

```
W1.1 git (đã xong, trừ data) ──► W1.1b un-ignore data (0,5 ngày)
        │
        ├──► W1.3 CI ──────────────► (mọi PR sau đó đều có cổng)
        │        │
        │        └──► W1.4 tách file (13 bước, mỗi bước cần CI xanh)
        │                     │
        │                     └──► W1.5 doc + dọn rác
        │
        └──► W2 (song song được, nhưng PR cuối phải sau W1.3)
                 W2.1 album.json ─► W2.2 AlbumRules ─► W2.3 handler+hook
                                                        │
                 W2.4 AlbumPanel (UI-Designer) ◄────────┤
                 W2.5 diary ◄───────────────────────────┤
                 W2.6 season summary ◄──────────────────┘
                 W2.7 save v5 ──► (phải trước W2.3 để có state)
```

Chặn cứng:
- **W1.3 trước W1.4** — tách 4.967 dòng mà không có CI là đánh bạc.
- **W2.7 (save v5) trước W2.3** — handler cần đường ghi hợp lệ.
- **W2.2 trước W2.3** — handler gọi rules.
- **W1.1b trước W1.3** — không có `assets/data` thì clone sạch không chạy test.
- W2.4 (panel) chỉ cần W2.2 + model §4.8 → **UI-Designer làm song song được** với W1.4, miễn không đụng `SceneRebuilder.gd` (chỉ `GameHUD` + `game/ui/`).

### 6.3 Ước lượng (ngày công, 1 người; ghi rõ khi song song)

| Việc | Ngày | Ghi chú |
|---|---|---|
| W1.1b un-ignore data + commit + sửa `.gitignore` | 0,5 | nhỏ nhưng chặn CI |
| W1.3 `ParseCheckAll` + `ci_check.py` + `ci.yml` + branch protection | 1,5 | gồm 2 lần chạy thử đỏ/xanh (AC-02.5) |
| W1.4 tách `SceneRebuilder` (13 bước) | **6,0** | ~0,4 ngày/bước gồm chạy test; VerifyGame 7 lần ≈ 3 giờ |
| W1.4b tách `Transit.gd` | 0,75 | |
| W1.5 doc drift D1–D5 + `.superpowers/sdd/base` + `git gc` | 0,75 | |
| W2.1 `album.json` (31 mục) | 1,0 | cần @ProductSpec chốt 3 điểm §4.1 |
| W2.2 `AlbumRules` + test | 1,0 | |
| W2.7 save v5 + `WRITABLE` + test | 1,0 | |
| W2.3 handler + 5 hook + test | 1,5 | |
| W2.4 `AlbumModel` + `AlbumPanel` 6 tab | 2,5 | SWE 1,5 + UI-Designer 1,0 (song song) |
| W2.5 nhật ký (`DiaryRules` + data + UI) | 1,0 | |
| W2.6 tổng kết mùa | 1,0 | |
| Buffer + VerifyGame cuối + sửa phát sinh | 1,5 | |
| **Tổng** | **≈ 19 ngày** | |

Với 2 người (SWE + UI-Designer) và W2.4/W2.5 song song với W1.4: **≈ 3 tuần lịch** (15 ngày làm việc), khớp ước lượng PRD.

### 6.4 Definition of Done

**W1 (A còn lại)**
- `git ls-files` có ≥ 1.400 file, trong đó `assets/data/` (25 file), `assets/cave2/` (2), `assets/places.json`, `assets/world/*.json`; `git status` sạch.
- CI xanh trên `main`; một PR cố tình sai 1 assert → đỏ; revert → xanh (AC-02.5, chạy thật).
- `tools/ParseCheckAll.gd` in `532+ files, failures: 0`.
- Không `.gd` nào > 1.500 dòng code (kể cả root).
- `SceneRebuilder.gd` ≤ 1.200 dòng code; `tests/test_scene_api.gd` xanh.
- 1.114 test cũ vẫn xanh, `min_tests.txt` khớp số thật.
- `CLAUDE.md` không còn "is not a git repo"; `README.md` ghi đúng số test và bỏ menu chất lượng; `plan6-story.md` được tick hoặc ghi chú "đã ship".

**W2 (B)**
- 6 tab: 5 nhóm sưu tầm đúng số mục thật (5/7/5/8/6 = 31) + Nhật ký; ô chưa gặp không lộ tên, có gợi ý vùng.
- `album_see` là đường duy nhất ghi `profile/album` (grep: ngoài handler + rules không có `"profile"]["album"`).
- Save v4 → v5 không mất gì; v5 round-trip; save rác vẫn vào game.
- Nhật ký: 3 ngày (có/không/có) → đúng 2 dòng, đúng thứ tự; ≤ 30 dòng; câu chữ trong `assets/data/diary.json`.
- Tổng kết mùa mở được khi chưa gặp gì (0, không chia 0).
- `VerifyGame -- --fresh` không có domain mới đỏ (log lưu `artifacts/verify/`).

---

## 7. Phụ lục

### 7.1 Việc @ProductSpec phải sửa trong PRD v1.1

1. AC-02.2: bỏ `SCRIPT ERROR`, dùng `PARSE FAIL` + `PARSE CHECK ALL done, failures: 0` + "quét ≥ 532 file" (C1).
2. R6: ghi "exit code không đáng tin **theo cả hai chiều**; đo 2026-11-14 là 0" (C2).
3. AC-03.1: phạm vi "mọi `.gd` ngoài `.superpowers/`, kể cả root"; thêm hạng mục tách `Transit.gd` 1.507 (C3).
4. AC-05.4: bỏ `items.json`, dùng `Items.has()` (C4).
5. W2.1/AC-05.2: 5 nhóm với số mục thật 5/7/5/8/6; bỏ ví dụ "7/24" (C6, C7).
6. W2.1 "tem mùa": định nghĩa = 6 tem theo `seasons.json` (C5).
7. W2.8: bỏ "bắt côn trùng" và "hái hoa" như cơ chế mới; thay bằng "nhìn thấy bướm/đom đóm" và "hái thảo dược / thu hoạch vườn" (C6).
8. §4.2: bỏ "records" (C8).
9. AC-03.3/AC-08: "1.114" → "không giảm so với `min_tests.txt`" (C9).
10. W1.1: thêm 4 đường dẫn dữ liệu phải vào git (C10).
11. Q2: ghi rõ **2 pack** vì giới hạn 2 GiB/file của GitHub Release (C11).
12. AC-03.4: VerifyGame ở 7 mốc thay vì 13 (hoặc cộng 2 ngày GPU).

### 7.2 Câu hỏi cần chốt (mặc định đã chọn, chỉ cần nói "OK")

- **Q-A** Nhóm "Côn trùng" = *nhìn thấy* 5 loài có sẵn (không thêm cơ chế bắt). *Mặc định: đồng ý.*
- **Q-B** "Tem" = 6 tem mùa, ghi theo `season/id`. *Mặc định: đồng ý.*
- **Q-C** VerifyGame 7 mốc thay vì 13. *Mặc định: đồng ý.*
- **Q-D** `SceneRebuilder` giữ state công khai, module chỉ giữ state riêng tư (không đổi API). *Mặc định: đồng ý — đây là điều kiện để AC-03.5 khả thi.*

### 7.3 Bàn giao

| Việc | Ai | Đầu ra |
|---|---|---|
| W1.1b, W1.3, W1.4, W1.5 | @SWE-Builder | PR theo từng bước §3.4 |
| W2.1–W2.3, W2.7, model §4.8 | @SWE-Builder | PR |
| W2.4, W2.5, W2.6 (hình thức) | @UI-Designer | mockup + `AlbumPanel`/`DiaryPanel` |
| Review từng PR | @Architect | checklist §3.5 + §6.4 |
| QA hồi quy, fuzz save v4/v5 | @QA-Sentinel | báo cáo + log |
| CI, branch protection, release asset pack | @DevOps-SRE | workflow + 2 zip + manifest |
| PRD v1.1 | @ProductSpec | §7.1 |

---

*Hết. Tài liệu này chỉ đọc repo; không file code nào bị sửa, không commit nào được tạo.*
