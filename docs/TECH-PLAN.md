# TECH-PLAN — Mùa Hè Năm Ấy — Kiến trúc kỹ thuật A → F

| | |
|---|---|
| **Dự án** | Mùa Hè Năm Ấy — Godot 4.7.2 + GDScript, `D:\game` |
| **Tài liệu** | TECH-PLAN v1.9 (kiến trúc tổng, phủ R1–R3) |
| **Ngày** | 2026-11-15 |
| **Tác giả** | @Architect (Principal Solution Architect) |
| **Trạng thái** | **Spec đã khép — PRD v2.14.** R1 **đủ 17/17 bước có code**, đã push `main` (code HEAD đo: `330ce43` = `origin/main`): hạ tầng bước 1–10, 16, 17 + W1.11–15 (Album, Nhật ký, Save v5) — `c832462`…`baff801`, cuối ngày `bf7f431` (`_ui_menu_active`) + `7c8f239` (nút "Mở Album" trong Sổ tay), `98eaf9f` (fix diary F1) + `550aa2f` (port 20 test adversarial từ QA → 1.211) + `b6ee501` (+2 test khóa grep guard → 1.213) + `16e7881` (sửa gốc flake `test_story_soi`) + `88a7621` (port 7 test `adv_guards` → `min_tests.txt` 1.220) + `7fbf5ee` (firefly `BACK_SPRING` 5→12) + `50b2d9b` (archery pin rng seed 2) + `47e4789` (docs PRD v2.13) + `330ce43` (**HUD AC-03B.4 — cụm nút đẩy 96 px = 48 dp khỏi cả hai cạnh: `GAP` 24→96, `ACTION_STEP` 110→104 ở `GameHUD.gd`; `EDGE` 12→50 ở `game/CombatHUD.gd`; mở rộng `tools/MeasureHudDiscs.gd` đo rect thật** — 3 file: 2 file UI đều nằm trong danh sách 4 file của AC-03B.5, file thứ ba là tool đo, không phải file HUD); CI `330ce43` **xanh 5/5** (run `43699285921`; 28 run: 20 xanh, 8 đỏ — mọi đỏ đã đóng); cổng local tại `330ce43`: `TESTS PASSED: 1220 run, 0 failed, 0 skipped`; 3 tool đo mới (`MeasureHudDiscs`, `CheckNpcBikes`, `CheckFloraOnRoads`) là cổng đứng; tài liệu này chỉ chốt kiến trúc, không chứa code |
| **Nguồn** | `docs/PRD.md` v2.11, `docs/R1-ALBUM-DIARY-SPEC.md` (644 dòng, @ProductSpec), `docs/TECH-DESIGN.md` (A+B chi tiết), `game/core/CONTRACTS.md`, đo trực tiếp repo ngày 2026-11-14, cập nhật trạng thái 15/11 tại `1e481cc` |
| **Phạm vi** | A (đóng gói/ổn định), B (album/nhật ký), C (căn cứ), D (hang 2–3 + 9 mini-game), E (phương tiện), F (lễ hội/tổng kết) |

> **Quan hệ với `TECH-DESIGN.md`:** TECH-DESIGN.md (848 dòng) là bản chi tiết của **A + B** — CI, tách `SceneRebuilder`, `album.json`, save v5, asset pack. Tài liệu này là bản **tổng A→F**: nó **kế thừa** TECH-DESIGN cho A/B và **bổ sung** C/D/E/F, đồng thời **sửa 3 điểm** ở TECH-DESIGN/PRD mà lần đo hôm nay cho thấy chưa đúng (§2). Khi hai tài liệu mâu thuẫn: **TECH-PLAN thắng** cho phần kiến trúc, PRD thắng cho phần phạm vi/AC.

> **Quy ước số liệu:** mọi con số trong bảng baseline là **đo trực tiếp hôm nay**; con số suy ra ghi **[ước lượng]** kèm cách tính. Không có số bịa.

---

## 0. Tóm tắt cho người duyệt

**Kết luận kỹ thuật:** nền hiện tại **đủ tốt để làm C/D/E/F** — `game/core` đã là kiến trúc Rules + Handler + Data đúng chuẩn, save có migration, test 1.189 hàm. Vấn đề không phải kiến trúc sai mà là **ba chỗ nền chưa kín**: phân phối asset, cổng hồi quy, và một file **5.605 dòng** (`SceneRebuilder`). Làm đúng thứ tự A → F thì mỗi phase chỉ **thêm** module, không phải sửa cái cũ.

**Bốn quyết định lớn nhất của tài liệu này:**

1. **Asset đi GitLab dạng bundle có manifest + checksum, KHÔNG dùng Git LFS** (ADR-01). Lý do: asset là blob nhị phân 2 GB, không diff, chỉ phân phối một chiều; LFS bắt mọi máy cài client và trả bandwidth, còn bundle cho phép chia pack, tải lại idempotent, và không phình `.git`.
2. **APK 1.735 MB không phải do texture** — 1.464/1.633 file import đã ở chế độ VRAM compressed. Nguyên nhân thật là **export filter đang pack cả `.bin` (224 MB) + `.json` (52 MB) thô**, native libs không nén, và mesh chưa LOD (ADR-02). Sửa đúng chỗ này rẻ hơn nhiều so với hạ chất lượng texture.
3. **Cổng "chạy game thật" được tự động hoá một phần** bằng cách thêm domain `golden` vào `VerifyGame` (đã có hạ tầng tag/`--only`, ảnh chụp, heartbeat) — không xây hệ thống mới (ADR-09).
4. **Mỗi phase = 1 bộ ba `Rules` (thuần) + `Actions` (handler) + `data/*.json`**, không viết logic trong scene. Đây là luật đã có trong `CONTRACTS.md`; C/D/E/F phải theo, nếu không 23 tuần sẽ thành 136k dòng thứ hai không test được (ADR-06).

---

## 1. Baseline kỹ thuật — đo lại 2026-11-14; cập nhật commit/test 15/11 tại `1e481cc`

### 1.1 Repo & môi trường

| Hạng mục | Giá trị đo | Ghi chú |
|---|---|---|
| Commit hiện tại | `330ce43` (HEAD `main`, đồng bộ `origin/main`) — **62 commit** (59 kể từ baseline `81f76b6`) | baseline `81f76b6` là 3 commit |
| File tracked | **1.455 file / 37,1 MB** (đo lại 15/11 tại `330ce43` — commit này chỉ sửa 3 file sẵn có) | baseline `81f76b6`: 1.384 file / 35,1 MB (PRD AC-01.1/01.4) |
| `.git` | **35,5 MB** (đo 15/11 tại `330ce43`) | `git gc --aggressive` đã chạy (`538dff6`: 781,9 MB → 34,4 MB); W1.6 xong |
| Remote source | `github.com/1bilstar/mua-he-nam-ay` | giữ nguyên |
| GitLab | `git.thuongh.xyz`, API **19.5.3**, `enterprise:false` (CE self-hosted) | đã đăng nhập sẵn bằng `glab` (user `thuong.truong`); **không cần xin token mới** |
| Godot | 4.7.2 stable, `Godot_v4.7.2-stable_win64_console.exe` | `GODOT_BIN` trong `tools/test_parallel.py` |

**Hệ quả của việc GitLab là CE self-hosted:** không có hạn mức dung lượng project kiểu gitlab.com, nhưng **cũng không có geo/HA** — sao lưu asset là trách nhiệm của ta. Vì vậy bundle phải có `SHA256SUMS` và bản gốc vẫn nằm trên máy dev. Đây là lý do kỹ thuật để **không** đặt asset làm nguồn duy nhất trên GitLab.

### 1.2 Code

| Hạng mục | Giá trị đo | Cách đo |
|---|---|---|
| File `.gd` (không tính `.superpowers/`) | **532** | `Get-ChildItem -Recurse -Filter *.gd` |
| Tổng dòng GDScript | **153.484 dòng vật lý / 136.204 LOC** | `(Get-Content).Count` = vật lý; đếm dòng không rỗng = LOC |
| Hàm `func test_` | **1.220** (đo lại 15/11 tại `330ce43`) | grep trong `tests/` |
| File lớn nhất | `SceneRebuilder.gd` **5.605 dòng (4.967 LOC) / 216 KB** | |
| File > 1.500 LOC khác | `game/world/Transit.gd` **1.643 dòng (1.507 LOC)** | **AC-04.1 hiện đã fail sẵn** — xem §2.4 |
| Cận ngưỡng (LOC) | `Enemy.gd` 1.496, `Railway.gd` 1.465, `vehicles/Bicycle.gd` 1.459, `WorldTown.gd` 1.437 | sau `baff801` (W1.13): `Enemy.gd` **1.499 dòng vật lý**, dưới ngưỡng P7 1.500 |
| File > 1.500 **dòng vật lý** | **9 file**: `SceneRebuilder` 5.605, `tools/CaptureViews.gd` 2.319, `Enemy` 1.670, `Transit` 1.643, `Bicycle` 1.632, `Railway` 1.595, `Cave` 1.588, `WorldTown` 1.567, `Vehicles` 1.530 | đo lại 2026-11-14. Chỉ `SceneRebuilder` + `Transit` thuộc R1; 7 file còn lại là nợ ngoài phạm vi |
| `game/core` | 35 file, gồm 12 Rules + 11 Actions + 4 puzzle kinds + `CONTRACTS.md` | |
| Nhánh thư mục `game/` | `world` 45, `life` 71, `core` 35, `story` 16, `quest` 10, `mountain` 9, `vfx` 9, `cave2` 7, `puzzle` 7 | |

### 1.3 Asset & build

| Hạng mục | Giá trị đo | Ghi chú |
|---|---|---|
| `assets/` | **2.043 MB** / 3.626 file | không vào git |
| File `.import` | **1.633** | 1.464 `compress/mode=2` (VRAM), 47 `mode=0` (lossless), 122 không có khoá mode |
| `.bin` | 272 file / **224 MB** | buffer của `.glb` + bake |
| `.json` | 44 file / **52 MB** | phần lớn là dữ liệu bake, `assets/data` chỉ 116 KB |
| `.res` | 5 file / **212 MB** | `terrain_albedo/normal/orm` (~58 MB mỗi file) + 2 realism |
| `.glb` | 1.090 file / 775,7 MB | từ PRD; 5 file nặng nhất 18–38 MB |
| APK hiện có | **1.735 MB** | `artifacts/release/MuaHeNamAy.apk` |
| Cấu hình Android | `export_filter=all_resources`, `include_filter="*.json, *.bin, *.txt"`, `gradle_build/export_format="aab"`, `compress_native_libraries=false` | **đây là nguyên nhân chính của APK nặng** |
| Texture Android | preset **không** khai báo `texture_format/etc2_astc` → dùng mặc định engine (**true**) | preset Windows mới đặt `false` |

### 1.4 Hạ tầng QC đang có (quan trọng: đã có nhiều hơn PRD mô tả)

| Công cụ | Thực trạng | Dùng được cho |
|---|---|---|
| `tests/run_tests.gd` | tự quét `tests/**/test_*.gd`, hỗ trợ `--only=` và `--shard=i/n` | CI |
| `tools/test_parallel.py` | chạy N shard song song, merge kết quả | CI |
| `tools/ParseCheck.gd` | **chỉ** load `SceneRebuilder.gd` + `game/world/` | **chưa đủ** cho CI (xem §2.3) |
| `VerifyGame.gd` | 783 dòng, **12 domain** trong `tools/verify/`, có `--only`/`--skip`/`--list`, heartbeat 30 s, tự chụp ảnh | cổng "chạy game thật" |
| `tools/Capture*.gd` | ~60 script chụp ảnh từng hệ thống | bằng chứng A/B, golden path |
| `tools/PlayGamePreview.gd` | boot game + 1 ảnh HUD | smoke test thủ công |
| CI | **không có** `.github/` | phải tạo ở W1.4 |

**Kết luận baseline:** phần khó nhất của "chạy game thật" **đã có sẵn** dưới dạng `VerifyGame` + 12 domain + capture. Kế hoạch chỉ cần **thêm 1 domain** và một mẫu báo cáo, không xây từ đầu.

---

## 2. Ba điểm sửa so với PRD/TECH-DESIGN (phát hiện hôm nay)

### 2.1 R12 — `etc2_astc=false` trên Android: **báo động giả**

PRD §1.6 ghi "`export_presets.cfg` Android đặt `texture_format/etc2_astc=false` trong khi `project.godot` bật `import_etc2_astc=true`".

**Đo lại:** chuỗi `texture_format/etc2_astc=false` chỉ xuất hiện **một lần**, trong `[preset.0]` (**Windows Desktop**). Preset Android (`[preset.1]`) **không có khoá này** → Godot dùng mặc định `true`. Cộng với 1.464/1.633 file đã `compress/mode=2`, texture **không phải** nguyên nhân APK 1.735 MB.

**Hệ quả:** bỏ W1.3 khỏi việc "bật lại etc2_astc"; chuyển sang kiểm bằng 1 lệnh export + đọc `--verbose` để xác nhận texture đi ra dạng `ctex` VRAM. Nếu ai đó "sửa" theo PRD cũ, họ sẽ sửa file Windows và **không đổi được APK** — mất 1–2 ngày vô ích. Đây là loại lỗi tài liệu đắt nhất: nó chỉ sai hướng, không sai số.

### 2.2 APK nặng vì export filter + native libs + mesh, không vì texture

| Nguồn phình | Bằng chứng | Ước tính dư |
|---|---|---|
| `.bin` thô vào pck | `include_filter="*.bin"`, 272 file / 224 MB | **~224 MB** (buffer `.glb` không cần khi đã import) |
| `.json` bake thô | `include_filter="*.json"`, 44 file / 52 MB | **~50 MB** (chỉ `assets/data/*.json` cần đọc runtime) |
| Native libs không nén | `compress_native_libraries=false` | **~20–40 MB** [ước lượng] |
| Mesh chưa LOD/decimate | 1.090 `.glb`, nhiều mesh Meshy | **~150–300 MB** [ước lượng] |
| Bake `.res` 212 MB | 3 texture terrain 58 MB mỗi cái | **~100 MB** nếu giảm chiều + nén lại [ước lượng] |

Tổng dư ước tính **~550–700 MB** → 1.735 MB về **~1,05–1,2 GB** mà **không đụng một texture hiển thị nào**. Đạt 1,0 GB cần thêm bước LOD; nếu vẫn không đạt thì mới đến phương án chia pack (§ADR-02, fallback).

### 2.3 `ParseCheck` chỉ phủ 1 file + 1 thư mục

`tools/ParseCheck.gd` chỉ load `res://SceneRebuilder.gd` và `res://game/world/`. Toàn bộ `game/core`, `game/life`, `game/story`, `game/quest`, `game/ui`, `game/menu`, `game/cave2` **không được parse-check**. Test suite che một phần (script nào được test load thì lỗi cú pháp sẽ lộ), nhưng một file UI không có test sẽ lọt.

**Hệ quả:** W1.4 phải có `tools/ParseCheckAll.gd` quét **mọi** `.gd` ngoài `tests/`/`tools/` (hoặc có danh sách skip có lý do), nếu không AC-03.2 chỉ đúng trên giấy.

### 2.4 AC-04.1 đã fail sẵn

AC-04.1 viết "không file `.gd` nào trong `game/` > 1.500 dòng". Đơn vị **phải** là **LOC** (dòng không rỗng), không phải dòng vật lý — toàn repo lệch 12% giữa hai cách đếm (153.484 vật lý / 136.204 LOC). Theo LOC, `game/world/Transit.gd` = **1.507 LOC** (1.643 dòng vật lý). Nghĩa là AC này **không thể đạt** dù tách `SceneRebuilder` hoàn hảo.

**Đề nghị sửa AC (1 dòng, gửi @ProductSpec):** "không file `.gd` nào trong `game/` > 1.500 **LOC**, **trừ `Transit.gd` phải xuống ≤ 1.500 trong cùng W1.5**; file mới ≤ 800 LOC". Tách 7 dòng khỏi `Transit.gd` là việc 30 phút, rẻ hơn nhiều so với tranh luận ngưỡng.

---

## 3. Nguyên tắc kiến trúc (bất biến — mọi PR vi phạm sẽ bị trả lại)

Đây là bản rút gọn có thẩm quyền từ `game/core/CONTRACTS.md`. C/D/E/F **không được** tạo luật mới ngoài danh sách này.

| # | Luật | Cách kiểm trong review |
|---|---|---|
| **P1** | **Rules thuần**: `game/core/*Rules.gd` không `preload` scene, không `Node`, không đọc `Input`, không `get_node`. Chỉ nhận Dictionary/primitive, trả Dictionary. | grep `extends`, `get_node`, `Input.` trong file Rules |
| **P2** | **Handler thuần**: không ghi state, không gọi `inventory.add/remove/coins`, không `randi()`. Trả `{ok, error, events, ...}`. | đọc handler + test contract |
| **P3** | **Chỉ `LocalService.apply()` ghi state.** UI/scene không chạm `core.data` (trừ đọc). Mọi đường ghi mới phải thêm vào `WRITABLE`/`WRITABLE_EXACT` **kèm test**. | grep `core.data\[` ngoài `game/core/` |
| **P4** | **Data-driven**: giá, công thức, phòng hang, câu thoại nằm trong `assets/data/`; code không hardcode id/giá. | grep số ma thuật trong file mới |
| **P5** | **Save additive**: chỉ thêm khoá, không đổi nghĩa khoá cũ, không xoá khoá. Mỗi version bump phải có test migration từ **mọi** version cũ. | đọc `SaveGame.gd` + `tests/core/test_save_*.gd` |
| **P6** | **Determinism**: mọi ngẫu nhiên dùng `SeededRng` với parts `[purpose, seed, object_id, counter]`. Không `randi()`/`randf()`. | grep |
| **P7** | **Kích thước file**: file mới ≤ 800 **LOC**; file cũ không tăng; `SceneRebuilder.gd` ≤ **3.000 dòng vật lý ở cuối R1** và ≤ 1.500 LOC ở cuối R2 (xem ADR-04 — dải dòng hiện tại không đạt 1.500 trong R1). | `(Get-Content).Count` + đếm dòng không rỗng, trong CI |
| **P8** | **Không đụng pipeline bake thế giới** (`gen_world.py`, `gen_transit.py`, `gen_mountains.py`). Ngoại lệ **duy nhất**: `gen_secret_cave.py` (hang là asset riêng 906 KB, không phải thế giới) — xem ADR-06/D. | diff |
| **P9** | **Mỗi tính năng mới = 1 bộ**: `Rules` + `Actions` + `data` + `test` + 1 dòng hook. Thiếu một món là chưa xong. | checklist DoD §12 |

---

## 4. Quyết định kiến trúc (ADR)

Mỗi ADR ghi: bối cảnh → quyết định → phương án đã loại (và vì sao) → hệ quả → cách kiểm.

---

### ADR-01 — Phân phối asset: bundle + manifest trên GitLab, không dùng LFS

**Bối cảnh.** `assets/` 2.043 MB / 3.626 file, không vào git (đúng). GitLab self-hosted CE 19.5.3, đã đăng nhập. Cần: clone mới dựng lại được, tải lại idempotent, không phình `.git`, không bắt dev cài thêm client.

**Quyết định.**
- Repo riêng: `git.thuongh.xyz/thuong.truong/mua-he-nam-ay-assets` (private).
- Nội dung repo: **chỉ** file nén + manifest, không phải cây asset thô.
- Mỗi lần phát hành asset: tag `assets-v<N>` với 3 pack + manifest:

```
assets-v1/
  manifest.json          # {version, created, godot, packs:[{name, file, bytes, sha256, files}]}
  SHA256SUMS
  assets-base.tar.zst    # assets/data, shaders, ui, characters, meshy/fit.json  (bắt buộc để boot)
  assets-world.tar.zst   # terrain, models, baked .res, cave2, props             (bắt buộc để vào game)
  assets-audio.tar.zst   # audio, music
```

- `tools/fetch_assets.ps1 -Tag assets-v1 [-Packs base,world] [-Force]`:
  1. đọc `manifest.json` từ tag (API GitLab, không cần clone),
  2. so `assets/.asset-version` — khớp thì in `checksum OK` và thoát (idempotent),
  3. tải pack thiếu vào `%TEMP%`, verify SHA-256, giải nén vào `assets/`, ghi `.asset-version`.
- Pack chia theo **thứ tự cần để chạy**, không theo loại file — để sau này có thể "tải trước phần cần, phần còn lại nền" mà không đổi script.

**Phương án đã loại.**
- **Git LFS**: mỗi máy phải cài `git-lfs`, mọi `git clone` kéo 2 GB qua LFS kể cả khi chỉ sửa 1 dòng GDScript, bandwidth tính vào hạn mức, và `git lfs migrate` trên `.git` 782 MB là thao tác không thể hoàn tác. Với asset **chỉ đọc, chỉ phân phối một chiều**, LFS trả giá cho khả năng ta không dùng (diff/merge từng file nhị phân).
- **Git submodule**: clone đôi, `--recursive` là bẫy quen thuộc, và version asset bị khoá vào commit source — muốn cập nhật asset phải commit source.
- **GitLab Package Registry**: đúng bài nhưng thêm một API + auth riêng cho CI; để làm **fallback** nếu GitLab instance chặn release asset lớn.
- **GitHub Release**: chặn file > 100 MB, 2 GB phải chia ~25 file — chính là lý do Q2 đổi sang GitLab.

**Hệ quả.** Clone mới = `git clone` (35 MB) + `fetch_assets` (~2 GB) + `--headless --import`. Người chỉ sửa code không cần tải lại. Nhược: asset không có lịch sử từng file (chấp nhận — asset do tool sinh, không merge tay); phải tự sao lưu (đã ghi ở §1.1).

**Kiểm.** AC-02.1 (2 lần chạy), AC-01.5 (clone khô), và một test CI `tools/check_asset_manifest.py` đối chiếu `manifest.json` với `assets/` thật.

---

### ADR-02 — Tối ưu mobile: đo trước, sửa cấu hình trước, đụng nội dung sau

**Bối cảnh.** APK 1.735 MB; mục tiêu ≤ 1,0 GB; ràng buộc "không giảm chất lượng". §2.2 cho thấy phần lớn dung lượng dư **không nằm ở texture hiển thị**.

**Quyết định — 5 bước, theo thứ tự tỉ lệ lợi/rủi ro, mỗi bước có cổng đo riêng:**

| Bước | Việc | Lợi [ước lượng] | Rủi ro chất lượng | Cổng |
|---|---|---|---|---|
| **M1** | Thay `include_filter="*.json, *.bin, *.txt"` bằng **whitelist đúng 17 đường dẫn runtime** (xem dưới); bỏ phần còn lại | −270 MB | **không** nếu whitelist đúng | export + so `pck` size; chạy golden path + vào hang |
| **M2** | `compress_native_libraries=true`; xác nhận `export_format` (aab vs apk) khớp `export_path` | −20…40 MB | không | APK cài được, FPS không đổi |
| **M3** | Dedupe mesh trùng + bật LOD import cho `.glb` > 20k tris; decimate mesh Meshy ở khoảng cách > 20 m | −150…300 MB | thấp (LOD) | A/B 3 cảnh + FPS −5% |
| **M4** | Bake `.res` terrain: kiểm tra có thể giảm 4K→2K mà **không** đổi hình (đo SSIM) hoặc nén lại lossless | −50…100 MB | **trung bình** | SSIM ≥ 0,98; nếu thấp → hoàn nguyên file đó, ghi ngoại lệ |
| **M5** | Audio: chỉ re-encode nếu cần; tổng audio chỉ 11,8 MB nên **hạ ưu tiên** | ~0 | — | — |

**Whitelist runtime (đo bằng grep `res://assets/.*\.(bin|json)` trong `game/` + `SceneRebuilder.gd`, 2026-11-14):**

```
assets/data/**.json            (DataStore quét cả thư mục)
assets/scene.json
assets/foliage.json
assets/loose_props.json
assets/places.json
assets/prop_colliders.json
assets/props/yard_props.json
assets/map/map.json
assets/meshy/fit.json
assets/audio/audio_manifest.json
assets/textures/grass_mask.json
assets/textures/layers.json
assets/world/enemy_zones.json
assets/world/transit.json
assets/cave2/floor1_meta.json
assets/cave2/floor1_mesh.bin     ← BẮT BUỘC: hang đọc .bin lúc chạy
```

> **Cảnh báo cho người làm M1:** bỏ `*.bin` "cho nhanh" sẽ làm **hang không vào được** (`SecretCave` đọc `floor1_mesh.bin`). Đây là ví dụ điển hình của việc tối ưu theo đuôi file thay vì theo hành vi — và là lý do `asset_census.py` phải có cột `runtime_read` trước khi sửa `export_presets.cfg`.

**Ngưỡng "không giảm chất lượng" (định nghĩa để nghiệm thu được):**
1. **SSIM ≥ 0,98** trên 3 ảnh A/B cố định (làng 7:00, hang tầng 1, biển 17:00), chụp bằng `Capture*` sẵn có, ở khoảng cách chơi 1–30 m.
2. **Texel density**: không texture nào bị giảm chiều dưới ngưỡng `pixel/mét` đã chốt cho khoảng cách quan sát gần nhất của vật thể đó; ngoại lệ phải ghi lý do.
3. **FPS**: trung bình 60 s trên thiết bị tham chiếu không giảm > 5%; `AutoQuality` giữ nguyên mức.
4. **Độ phân giải hiển thị không đổi**: cấm đổi `viewport`/`scaling` để "đạt số".

**Công cụ bắt buộc trước M1:** `tools/asset_census.py` → `artifacts/asset-census.csv` với cột `path, ext, bytes, used_in_code, used_in_scene, runtime_read, tris, tex_w, tex_h, compress_mode`. Không có census thì mọi con số trên là phỏng đoán — và ta sẽ lại đi sửa sai chỗ như R12.

**Phương án đã loại.**
- **Giảm độ phân giải texture hàng loạt**: phá AC-02.5, không cần thiết vì texture đã VRAM compressed.
- **Chia asset theo tiến trình tải ngay từ đầu**: thay đổi kiến trúc runtime (streaming, kiểm tra thiếu file, UI tải) — chỉ dùng làm **fallback** nếu sau M4 vẫn > 1,0 GB (G3).
- **Đổi sang `mobile` renderer**: đã là `mobile` rồi.
- **Nén APK bằng công cụ ngoài (apksigner/zipalign thủ công)**: không giải quyết pck.

**Hệ quả.** Nếu M1–M4 đạt, không phải hy sinh một pixel nào. Nếu không đạt, quyết định chia pack là quyết định **kiến trúc**, cần người dùng duyệt lại (Q3 §11).

---

### ADR-03 — CI: GitHub Actions là lưới hồi quy, `VerifyGame` là cổng chất lượng

**Bối cảnh.** Q3 đã chốt: "chạy game thật là cổng chính, unit test sau". Không có CI. Runner trả exit code không đáng tin (đo hôm nay exit 0, nhưng lịch sử đã có lúc 1 do leak RID).

**Quyết định.** Hai tầng, không trộn:

**Tầng 1 — CI, mỗi push/PR, mục tiêu < 10 phút, không cần GPU:**
1. `parse-all`: `tools/ParseCheckAll.gd` quét mọi `.gd` (trừ `tests/`, `tools/` — có skip list), fail nếu `failures > 0`.
2. `data`: chạy `DataStore.problems()` trong một test riêng, fail nếu khác rỗng. **Đây là lưới bắt lỗi dữ liệu cho C/D/E/F.**
3. `tests`: `tools/test_parallel.py 4`, đọc **stdout**: fail nếu thiếu `TESTS PASSED:`, nếu `failed` ≠ 0, hoặc `run + skipped ≠ min_tests.txt` (**1.189** sau W1.11–15; cổng đọc số từ `min_tests.txt`, không hardcode).
4. `guards`: fail nếu có file tracked > 100 MB, nếu `git ls-files assets` khác rỗng, nếu `android/` lọt vào, nếu file `.gd` trong `game/` > ngưỡng P7.
5. `docs`: (tuỳ chọn) fail nếu `README.md` nhắc số test khác số thật.

**Tầng 2 — `VerifyGame`, thủ công theo phase và trước merge lớn, ~25 phút, cần GPU:**
- Chạy đủ 12 domain + domain mới `golden`.
- Bắt buộc với PR đụng: `SceneRebuilder`, `PlayerController`, camera, save, `core/`, asset pipeline.
- Không đưa vào CI vì cần GPU và 25 phút.

**Tầng 3 — golden path 12 mục, thủ công, ~30 phút, cuối mỗi release:** checklist Phụ lục A của PRD, có ảnh + log.

**Phương án đã loại.**
- **Đưa `VerifyGame` vào CI**: 25 phút × mỗi push, cần GPU runner (tiền + phức tạp), và PR nhỏ sẽ bị chặn vô ích.
- **Chỉ tin exit code**: đã có tiền lệ sai. Luôn parse stdout.
- **Chạy test tuần tự**: 1.189 test + 9 mini-game mới sẽ vượt 10 phút; đã có `test_parallel.py` nên dùng luôn.
- **Self-hosted runner ngay**: thêm một máy phải bảo trì; chỉ cân nhắc khi CI > 15 phút thường xuyên.

**Hệ quả.** CI xanh **không** có nghĩa là game chạy được — đó là lý do có tầng 2/3. Ngược lại, tầng 2/3 **không** thay được CI: một PR đổi 1 dòng `SeasonRules` sẽ không ai chạy 25 phút, nhưng CI bắt được trong 8 phút.

**Kiểm.** AC-03.1 → 03.6, cộng thêm: cố tình xoá 1 dòng trong `PuzzleRules` → CI đỏ; thêm 1 khoá rác vào `album.json` → job `data` đỏ.

---

### ADR-04 — Tách `SceneRebuilder.gd`: 5 module theo "vùng ít tham chiếu", không chia đôi file

**Bối cảnh.** **5.605 dòng vật lý (4.967 LOC) / 216 KB** gánh: dựng cảnh, camera, input, nhân vật, NPC, hoạt động, hang, HUD, service wiring, ngày mới, quick travel. Đây là nơi **mọi** tính năng mới sẽ chạm vào → nếu không tách, C/D/E/F sẽ tạo xung đột merge và hồi quy mỗi tuần.

**Quyết định.** GDScript **không có partial class**, nên "tách" = chuyển hàm sang **node con** có tham chiếu `game`. Vì vậy chỉ tách nơi **số call-site bên ngoài nhỏ** và **state cục bộ rõ**. Đo bằng `grep -c` trước khi tách; nếu một vùng có > 40 tham chiếu chéo, **không tách** ở giai đoạn này (để tránh "tách cho đẹp" mà sinh 200 dòng shim).

| Bước | Module đích | Vùng dòng (dòng vật lý, file 5.605 dòng) | Dòng thực chuyển | Còn lại (vật lý → ~LOC) | Vì sao tách được |
|---|---|---|---|---|---|
| **S1** | `game/camera/CameraRig.gd` | 112–170, 4140–4738 | **658** | 4.947 → ~4.385 | camera gần như độc lập: `cam_yaw/pitch/distance`, `_cam_*`, `_update_camera*`, `_update_fov` |
| **S2** | `game/world/SceneAssembly.gd` | 931–1405, 1655–1721, 3468–3704, 5486–5610 | **904** | 4.043 → ~3.585 | đọc manifest → terrain → asset → instance → collider → ambience → label; chỉ trả về `scene_root` + `prefab_cache` |
| **S3** | `game/ui/InteractionRouter.gd` | 2959–3143, 3794–3899 | **291** | 3.752 → ~3.327 | `register_interactable`, `_interactable_priority`, `_interact`, `_pickup`, `_prompt` — thuần điều phối |
| **S4** | `game/core/CoreWiring.gd` | 317–437, 554–660, 2124–2159, 3716–3784 | **333** | 3.419 → ~3.032 | service setup, register handler, `_core_day_check`, `_on_core_events`, `_toast` |
| **S5** | `game/player/PlayerRig.gd` | 2159–2322, 2487–2750, 4007–4121 | **543** | 2.876 → ~2.550 | **rủi ro cao nhất** — input + physics + kame |

> **Đính chính số học (2026-11-14).** Bản trước ghi "còn ~2.100 dòng sau S4", tính từ 4.967 **LOC** trừ ước lượng LOC. Nhưng dải dòng trong bảng là **dòng vật lý**, và đo thật chúng chỉ chuyển ra **2.729 dòng**, không phải ~3.000. Nên **S1–S5 KHÔNG đạt P7 (≤ 1.500 LOC)**: còn ~2.876 dòng vật lý ≈ 2.550 LOC. Muốn đạt 1.500 LOC phải chuyển thêm ~1.000 dòng vật lý nữa (một vòng S6/S7 ở R2, hoặc mở rộng S2 — vùng 4738–5486 và 2322–2959 hiện chưa ai nhận).


**Luật diff (bắt buộc):** mỗi bước là **1 commit**, diff **chỉ di chuyển** code — không đổi biểu thức, không đổi thứ tự khởi tạo, không "tiện tay" đổi tên. Nếu buộc phải đổi interface, làm commit **riêng** ngay sau, có test.

**Cách giữ API công khai:** các script khác đang gọi `game._bike_*`, `game.aff_*`, `game._cave_*`, `game._toast`… Với module tách ra, `SceneRebuilder` giữ **hàm cùng tên** làm 1 dòng chuyển tiếp (`func _toast(m, p := false): _core.toast(m, p)`). Xoá shim chỉ sau khi `grep` = 0. Đây là nợ kỹ thuật **có hạn** và có ngày trả.

**Phương án đã loại.**
- **Chia đôi file 2.500/2.500**: hai nửa vẫn tham chiếu chéo toàn bộ state → tệ hơn hiện tại (không có ranh giới thật).
- **Viết lại `SceneRebuilder` từ đầu**: 5.605 dòng (4.967 LOC) hành vi đã ổn định + 1.189 test không phủ hết → rủi ro hồi quy không đo được. Không làm trong R1.
- **Tách cả 12 module trong một phase**: mỗi lần tách là một cơ hội làm đỏ 1.189 test; làm 4 bước có cổng thì dừng được ở bất kỳ đâu.
- **Dùng `class_name` + static**: không giải quyết state instance (camera cần `camera`, `player`).

**Hệ quả.** `SceneRebuilder` còn **~2.876 dòng vật lý (~2.550 LOC) sau S5** — **không** đạt 1.500. Vì vậy P7 phải viết theo lộ trình: **≤ 3.000 dòng vật lý ở cuối R1** (đo bằng dòng vật lý, không phải LOC) và **≤ 1.500 LOC ở cuối R2** sau vòng tách S6/S7. Tuyên bố "đạt P7 trong W1.5" là **sai** với dải dòng hiện tại — sửa ở PRD thay vì ép code.

---

### ADR-05 — Save: một lần bump mỗi release (v5 → v6 → v7), migration có ma trận test

**Bối cảnh.** Hiện `SaveGame.VERSION = 4`, đã có migration. B cần `album`/`diary`; C cần `base`/`crafts`; E cần `vehicles`/`gates`; F cần `titles`/`season_summary`. PRD chỉ định v5 (B) và v6 (C) — **thiếu version cho R3**.

**Quyết định.** Bump **một lần mỗi release**, không bump theo phase:
- **v5** (cuối R1): `profile/album`, `profile/diary`.
- **v6** (cuối R2): `profile/base`, `profile/crafts`.
- **v7** (cuối R3): `profile/vehicles`, `profile/gates`, `profile/titles`, `profile/season_summary`.

**Quy tắc migration (áp dụng cho mọi lần bump):**
1. Hàm `_migrate_vN(d)` **thuần**, không đọc file, không đọc `Time`.
2. Chạy **chuỗi** v4→v5→v6→v7; đồng thời có đường tắt v4→v7 cùng kết quả (test so sánh).
3. Khoá thiếu/sai kiểu → **bù mặc định**, không xoá phần còn lại; ghi 1 dòng log.
4. Giữ `.bak` trước khi ghi đè; nếu parse lỗi → vào save mới, không crash.
5. **Không** đổi nghĩa khoá cũ. Nếu buộc đổi, thêm khoá mới + đọc cả hai trong 1 version.

**Ma trận test bắt buộc** (`tests/core/test_save_migration.gd`): nguồn × đích = {v4, v5, v6, v7} × {v5, v6, v7} + round-trip mỗi version + save hỏng + save thiếu khoá + save sai kiểu. Đây là **16 tổ hợp**, không phải 1.

**Phương án đã loại.**
- **Bump theo phase (v5..v9)**: ma trận migration nổ theo bình phương; mỗi phase một lần bump = 5 lần rủi ro cho cùng một lượng dữ liệu.
- **Không bump, nhét vào `profile/flags`**: mất kiểu dữ liệu, `WRITABLE` không kiểm được, và `flags` là `{id: value}` phẳng — album cần cấu trúc 2 tầng.
- **Serialize toàn bộ `CoreState` không version**: đã có version, bỏ là thoái lui.

**Hệ quả.** Người chơi từ bản R1 mở R3 sẽ đi qua 2 lần migrate — phải test đúng đường đó (v5→v7), không chỉ v4→v7.

---

### ADR-06 — Kiến trúc C/D/E/F: mỗi hệ thống là Rules + Actions + Data + Scene + Test

**Bối cảnh.** C/D/E/F thêm ~15.000–18.000 dòng [ước lượng từ PRD §4.3]. Nếu viết theo kiểu cũ (logic trong `SceneRebuilder`/scene node) thì không test được và sẽ tái tạo đúng vấn đề đang có.

**Quyết định — bản đồ file đích:**

| Phase | Rules (thuần) | Actions (handler) | Data | Scene/UI | Test |
|---|---|---|---|---|---|
| **C** | `BaseRules.gd` (cấp, giá, unlock), `CraftRules.gd` (công thức) | `BaseActions.gd` (`base_upgrade`, `base_craft`, `base_display`) | `base.json`, `crafts.json` | `life/base/TreeHouse.gd`, `ui/BasePanel.gd` | `test_base_rules`, `test_base_actions`, `test_crafts` |
| **D** | `PuzzleRules` +8 kind; `CaveRules.gd` (tầng, lối, khoá); `TrapRules` +2 | `ChestActions` mở rộng (tier), `CaveActions.gd` (`cave_enter`, `cave_shortcut`) | `puzzles.json` 5 bậc, `cave_rooms_2/3.json`, `traps.json` | `cave2/SecretCave.gd` (nhận `floor`), `puzzle/scenes/*.gd` ×9 | `test_puzzle_<kind>` ×8, `test_cave_rules`, `test_traps` |
| **E** | `GliderRules.gd`, `BoatRules.gd`, `GateRules.gd`, `VehicleRules.gd` (chung) | `VehicleActions.gd` (`vehicle_unlock`, `gate_use`) | `vehicles.json`, `gates.json` | `life/vehicles/Glider.gd`, `Boat.gd`, `Cloud.gd`; `world/Gate.gd` | `test_glider`, `test_boat`, `test_gate`, `test_vehicle_unlock` |
| **F** | `FestivalRules.gd`, `StampShopRules.gd`, `SeasonSummaryRules.gd` | `FestivalActions.gd` (`festival_score`, `stamp_buy`), `SeasonActions.gd` (`season_close`) | `festival.json`, `stamp_shop.json`, `titles.json` | `life/festival/*.gd`, `ui/SeasonSummaryPanel.gd` | `test_festival`, `test_stamp_shop`, `test_season_summary` |

**Ba quyết định con quan trọng:**

**C — Căn cứ.** `BaseRules` + `CraftRules` **tách hai file** vì công thức chế sẽ phình (≥ 6 món × 3–5 nguyên liệu) và có vòng đời riêng. `base_display` (tủ trưng bày) **đọc Album** qua `AlbumRules`, không lưu bản sao dữ liệu — tránh hai nguồn sự thật.

**D — Hang tầng 2–3.** `SecretCave.gd` hiện **hardcode** `META = "res://assets/cave2/floor1_meta.json"` và mesh `.bin` đi kèm. Quyết định: **mở rộng `tools/gen_secret_cave.py`** sinh thêm `floor2/3_mesh.bin` + `_meta.json`, và biến `META`/`BIN` thành `@export var floor := 1` chọn file. Lý do: giữ nguyên đường render/collision đã ổn định (700 dòng + `TerrainHole`), không viết bộ dựng hang thứ hai. Đây là **ngoại lệ P8** đã ghi rõ: hang không phải thế giới, bake 906 KB, chạy lại vài giây.
- Tầng nối nhau bằng `anchors.stairs` + `CaveRules.can_descend(state)`; lối tắt một chiều = corridor có `one_way: true` (schema đã có `corridors`, chỉ thêm khoá).
- **Hòm Quý/Huyền thoại**: `ChestActions` đã đúng cấu trúc; chỉ cần `chests.json` thêm tier + sửa `resolved_tier` (ADR-08).

**E — Phương tiện.** Không refactor `Bicycle.gd` (1.459 dòng, đang chạy, có pose + physics riêng). Định nghĩa interface **mới** cho 4 phương tiện mới:

```gdscript
# game/life/vehicles/VehicleHost.gd (interface, không phải base class)
# can_mount(player, at) -> bool
# mount(player) -> void
# dismount() -> void
# step(delta, input) -> void          # input: {move: Vector2, boost: bool, exit: bool}
# safe_return(reason) -> void         # hết nước/lật/hết nội lực
# save_state() -> Dictionary
```

`Bicycle` **không** implement interface này ở R1; nếu sau này cần, viết adapter 1 file. Lý do: đụng `Bicycle` + `PlayerController` + camera cùng lúc là rủi ro G9 mà PRD đã cảnh báo.

**F — Lễ hội.** `SeasonRules.info()` **đã** trả `festival: day >= 29`; F chỉ cần đọc cờ đó và nạp `festival.json`. Không sửa `SeasonRules` ngoài việc thêm test biên 28/29/35/36 (AC-27.5). Điểm thi dùng `daily/counters/festival_<activity>` — đúng cơ chế trần ngày sẵn có, không tạo bộ đếm mới.

**Phương án đã loại.**
- **Một `GameSystems.gd` lớn cho C/D/E/F**: tái tạo `SceneRebuilder`.
- **Viết lại hang bằng mesh procedural runtime**: chậm, khó collision, mất `TerrainHole` đã ổn.
- **Refactor `Bicycle` thành base class cho mọi phương tiện**: phá code đang chạy vì lợi ích lý thuyết; 4 phương tiện mới khác nhau về vật lý (bay/nước/đi bộ) nên kế thừa chung là ảo giác.
- **Cổng dịch chuyển dùng `_quick_travel` sẵn có**: `_quick_travel` là công cụ dev (dịch chuyển tức thời không điều kiện) — dùng cho gameplay sẽ bỏ qua điều kiện đá khắc/nội lực. Phải là `GateRules` riêng.

---

### ADR-07 — Mọi bảng dữ liệu mới phải đi qua `DataStore.problems()`

**Bối cảnh.** `DataStore` đã có `problems()` kiểm `chests`, `puzzles`, `quests`, `stories`, `hints` — đây là lưới bắt lỗi dữ liệu tốt nhất trong repo. C/D/E/F thêm 6 bảng mới; nếu không kiểm, lỗi sẽ nổ lúc chơi.

**Quyết định.** Mỗi bảng mới thêm một `_x_problems()` vào `DataStore.problems()` với các luật:
- mọi `id` tham chiếu phải tồn tại (nguyên liệu, vật phẩm, phòng, hòm, cổng);
- mọi số phải đúng kiểu và trong khoảng (giá > 0, cấp 1..5, tier ∈ `TIERS`);
- không id trùng; không khoá lạ;
- test `tests/core/test_data.gd` fail nếu `problems() != []`, và **CI job `data` chạy đúng test này**.

**Hệ quả.** Thêm một bảng = thêm một hàm kiểm + test. Đây là "thuế" nhỏ, đổi lại: 90% lỗi data (gõ sai id, thiếu bậc, giá âm) bị bắt trước khi mở game.

---

### ADR-08 — Sửa `resolved_tier()`: không âm thầm hạ bậc

**Bối cảnh.** `PuzzleRules.resolved_tier(kind, tier)` trả bậc thấp nhất khi bậc yêu cầu không tồn tại. Với `chests.json` hiện tại (max `hiem`) thì vô hại; khi D thêm hòm `quy`/`huyen_thoai`, hòm Quý sẽ **lặng lẽ** ra đề Thường — người chơi mất phần thưởng mà không ai biết.

**Quyết định.**
- `resolved_tier` trả `""` + `push_error` khi bậc không tồn tại (không hạ).
- `ChestActions.chest_puzzle` trả `{ok:false, error:"no_tier"}` — người chơi thấy "hòm này chưa mở được", không thấy đề sai.
- `puzzles.json`: **một commit duy nhất** thêm `quy`/`huyen_thoai` cho **cả 12 kind** (4 cũ + 8 mới), để không có trạng thái nửa vời.
- **Không đổi** tham số 3 bậc cũ → seed cũ vẫn sinh đề cũ (determinism giữ nguyên).

**Kiểm.** AC-17.5 + test: `resolved_tier("khoa_so","quy") == "quy"`; `resolved_tier("khoa_so","khong_co") == ""`; `chest_puzzle` trên hòm Quý trả `tier == "quy"` (đọc từ phản hồi service, không đọc UI).

**Phương án đã loại.** Giữ fallback + log: log không ai đọc trong game thật, và "im lặng" chính là lỗi đang cần sửa.

---

### ADR-09 — Cổng "chạy game thật": thêm domain `golden` vào `VerifyGame`

**Bối cảnh.** Q3: cổng chính là chạy game thật. `VerifyGame` đã có 12 domain, tag, `--only`, heartbeat, capture — nhưng chưa có một đường chạy **đúng 12 mục Phụ lục A** theo thứ tự.

**Quyết định.**
- Thêm `tools/verify/CheckGoldenPath.gd`, tag `golden`, chạy 12 bước Phụ lục A trên **save mới**, mỗi bước: `_check()` + `_capture()`.
- Bước nào fail → in `GOLDEN FAIL <n> <lý do>` và **dừng** (không chạy tiếp để tránh fail dây chuyền khó đọc).
- Xuất `artifacts/golden/<release>/report.md` (bảng 12 dòng Đạt/Không + đường dẫn ảnh) + `verify.log`.
- **Chỉ commit `report.md`** vào `docs/releases/`; ảnh ở `artifacts/` (đã gitignore) — tránh phình repo bằng PNG.
- Chạy: `godot --headless --path . --script res://VerifyGame.gd -- --only=golden` (cần GPU cho capture; nếu không có, chạy `--skip=capture`).

**Phương án đã loại.**
- **Checklist giấy 12 mục**: không so sánh được giữa release, không ai chạy đủ.
- **Selenium/automation ngoài**: game không phải web; input giả lập đã có trong `VerifyGame` (`_tap`, `_walk`, `_place`).
- **Chụp ảnh bằng tay**: 12 ảnh × 3 release, dễ quên; `Capture*` đã có sẵn.

**Hệ quả.** "Chạy game thật" trở thành **một lệnh + một bảng**, và phần thủ công còn lại là *cảm giác chơi* (đúng — máy không đánh giá được "vui").

---

### ADR-10 — Ngân sách hiệu năng mobile (để không tranh luận giữa chừng)

| Chỉ số | Ngưỡng | Đo bằng | Khi vượt |
|---|---|---|---|
| FPS trung bình 60 s (thiết bị tham chiếu) | ≥ 30, mục tiêu 60 | `tools/PerfSuite.gd` + log trên máy thật | chặn release |
| FPS sau tối ưu so với trước | ≥ 95% | cùng cảnh, cùng `AutoQuality` | hoàn nguyên bước tối ưu |
| APK | ≤ 1,0 GB | file size | xem ADR-02 fallback |
| Thời gian vào game (cold start → điều khiển được) | ≤ 25 s trên thiết bị tham chiếu | log mốc trong `SceneRebuilder._ready` | điều tra asset/stream |
| RAM đỉnh | ≤ 1,5 GB | `PerfProbe` | chặn release |
| File `.gd` | xem P7 | CI | chặn merge |

Không đặt ngưỡng cho thứ chưa đo được (draw call, tris) — sẽ bổ sung sau lần đo đầu trên thiết bị thật, tránh ngưỡng bịa.

---

## 5. Cấu trúc thư mục đích

```
D:\game\
  docs\
    PRD.md
    TECH-PLAN.md            ← tài liệu này
    TECH-DESIGN.md          ← chi tiết A+B (giữ)
    ASSET-OPT.md            ← bảng trước/sau tối ưu + ngoại lệ (W1.3)
    UI-UX.md                ← @UI-Designer
    releases\
      R1\report.md          ← bằng chứng golden path (chỉ markdown)
  game\
    core\
      BaseRules.gd  CraftRules.gd  CaveRules.gd
      GliderRules.gd  BoatRules.gd  GateRules.gd  VehicleRules.gd
      FestivalRules.gd  StampShopRules.gd  SeasonSummaryRules.gd
      AlbumRules.gd                       ← B
      actions\
        BaseActions.gd  CaveActions.gd  VehicleActions.gd
        FestivalActions.gd  SeasonActions.gd  AlbumActions.gd
      puzzles\                            ← 4 cũ + 8 mới
    camera\CameraRig.gd                   ← S1
    world\SceneAssembly.gd  Gate.gd       ← S2, E
    ui\InteractionRouter.gd  BasePanel.gd  AlbumPanel.gd  SeasonSummaryPanel.gd
    life\
      base\TreeHouse.gd                   ← C
      vehicles\Glider.gd  Boat.gd  Cloud.gd  VehicleHost.gd
      festival\FestivalGround.gd  StampStall.gd
    cave2\SecretCave.gd                   ← thêm `floor` export
  assets\data\
    album.json  base.json  crafts.json
    cave_rooms_2.json  cave_rooms_3.json
    vehicles.json  gates.json  festival.json  stamp_shop.json  titles.json
  tools\
    fetch_assets.ps1  ParseCheckAll.gd  asset_census.py  check_asset_manifest.py
    verify\CheckGoldenPath.gd
    gen_secret_cave.py                    ← thêm --floor 2|3
  tests\
    core\test_album_rules.gd  test_base_rules.gd  test_crafts.gd  ...
    core\test_save_migration.gd
```

**Luật phụ thuộc (một chiều):** `scene → actions → rules → data`. `rules` **không** được `preload` bất cứ thứ gì trong `game/life`, `game/ui`, `game/world`. Nếu cần, đó là dấu hiệu logic đang đặt sai chỗ.

---

## 6. Schema state (save) — chi tiết

Tất cả nằm trong `CoreState.data` (JSON), ghi **chỉ** qua handler. Cột "Ghi bởi" là action duy nhất được phép.

| Đường dẫn | Kiểu | Mặc định | Ghi bởi | Version | Ghi chú |
|---|---|---|---|---|---|
| `profile/album/ca/<id>` | `{day:int, place:String}` | không có = chưa gặp | `album_see` | v5 | 5 nhóm: `ca`, `hoa`, `con_trung`, `vat_pham_hang`, `tem` |
| `profile/album/.../<id>` | như trên | | `album_see` (4 nhóm hook) · `album_tem_sync` (riêng `tem`) | v5 | id phải có trong `album.json`; `tem` = đúng 8 id `AlbumRules.STAMPS` (v2.6) |
| `profile/diary` | `Array[{day:int, key:String, args:Dictionary}]` | `[]` | `diary_write` (rollover 6:00) | v5 | **đúng 30** dòng, cắt đầu |
| `profile/diary_day` | `{day:int, key:String, args:Dictionary}` | không có = hôm nay chưa có sự kiện | `diary_note` (ghi/merge) · `diary_write` (xoá sau khi chốt) | v5 | bộ đệm trong ngày để AC-08.1 chọn đúng **1** dòng; mảng 30 dòng không giữ được |
| `profile/base` | `{level:int, built_day:int}` | `{level:0, built_day:-1}` | `base_upgrade` | v6 | `level` 0..5; 0 = chưa có |
| `profile/base/display` | `{kind:String, id:String}` | `{}` | `base_display` | v6 | phải là mục **đã gặp** trong album |
| `profile/base/bed_day` | `int` | `-1` | `base_rest` | v6 | trần 1 lần/ngày |
| `profile/crafts` | `{id:int}` | `{}` | `base_craft` | v6 | số lượng đã chế |
| `profile/vehicles/<id>` | `{owned:bool, day:int, lost_day:int}` | `{}` | `vehicle_unlock` | v7 | id ∈ `vehicles.json` |
| `profile/gates` | `Array[String]` | `[]` | `gate_activate` | v7 | 5 id cố định |
| `profile/titles` | `Array[String]` | `[]` | `season_close` | v7 | danh hiệu đã đạt, giữ qua mùa |
| `profile/season_summary/<index>` | `{...}` | `{}` | `season_close` | v7 | `index` = mùa thứ n |
| `season/stamps` | `int` | `0` | (đã có) | v4 | tiền tệ mùa |
| `season/claimed/shop_<id>` | `true` | — | `stamp_buy` | v4 (tái dùng) | **không** cần version mới cho F |
| `daily/counters/festival_<act>` | `int` | `0` | `festival_score` | v4 (tái dùng) | trần ngày theo `economy.json` |
| `profile/flags/chests/<id>` | `{opened, attempt, locked_until}` | — | `chest_try` (đã có) | v4 | D thêm tier, không đổi schema |

**Thay đổi `LocalService` (1 dòng + test):**

```gdscript
const WRITABLE := [
  "quests/", "story/", "daily/counters/", "profile/pity/", "season/claimed/",
  "profile/flags/", "profile/mailbox/", "world/",
  "profile/album/", "profile/diary", "profile/diary_day", "profile/base/", "profile/crafts/",
  "profile/vehicles/", "profile/gates", "profile/titles", "profile/season_summary/",
]
```

> **v2.6:** `profile/album/` và `profile/diary` **đã có sẵn** trong danh sách này từ trước; chỉ thiếu `profile/diary_day`. (Đặc tả R1 §0.1 ghi "chưa có `profile/album/`" là **sai** — xem verdict của @Architect.)

**Vì sao `season/claimed/shop_<id>` tái dùng thay vì `profile/stamps_bought`:** `season/claimed` đã được reset đúng lúc chuyển mùa bởi `SeasonRules`, và `claimed` là nơi duy nhất đã có luật "mua rồi không mua lại". Tạo bộ đếm mới = hai nguồn sự thật cho cùng một câu hỏi.

**Không đổi:** `profile/materials`, `profile/pages`, `profile/pity`, `quests/`, `story/` — C/D/E/F chỉ **đọc/tiêu** các path này qua handler mới, không đổi cấu trúc.

---

## 7. API contract — các action mới

Quy ước chung (đã có trong `CONTRACTS.md`): handler **thuần**, trả `{ok, error, events, ...}`; `events` là `Events.add/put/spend/unlock`; service kiểm `affordable` **toàn bộ** trước khi apply (atomic); params **chỉ** mang ý định, không mang tiến trình.

| Action | Params | Thành công | Lỗi | Events | Ghi chú |
|---|---|---|---|---|---|
| `album_see` | `{kind, id, place?}` | `{ok:true, is_new:bool, completion:{seen,total}}` | `bad_kind`, `bad_id` | `put profile/album/<kind>/<id>` (chỉ lần đầu), `toast` | `kind` ∈ 4 nhóm hook (`ca/hoa/con_trung/vat_pham_hang`); `kind == "tem"` → `bad_kind` (chỉ `album_tem_sync` ghi tem). Lần 2: `is_new:false`, **không** event |
| `album_tem_sync` | `{}` | `{ok:true, granted:[String]}` | — | `put profile/album/tem/<id>` + `toast` mỗi id mới | **v2.6:** idempotent; gọi khi `AlbumPanel.open()` và mỗi `new_day`; **đọc state đã có** để suy ra 7 tem (không nhận params, không tin client) |
| `diary_note` | `{key, args}` | `{ok:true, stored:bool, key:String}` | `bad_key`, `bad_args` | `put profile/diary_day` | **v2.6:** ghi/merge **bộ đệm trong ngày** theo `priority` + `merge` của `diary.json`; `stored:false` khi sự kiện thua priority. **Không** ghi `profile/diary` |
| `diary_write` | `{}` | `{ok:true, added:bool, day:int}` | — | `put profile/diary`, xoá `profile/diary_day` | **v2.6:** rollover 6:00, **không** nhận `key/args` (chữ ký cũ sai — nó là "ghi thẳng", trái AC-08.1). Chỉ chốt ngày của `diary_day`; ngày trống → `added:false`; gọi 2 lần cùng ngày → lần 2 `added:false` |
| `base_upgrade` | `{}` | `{ok:true, level:int, cost:{xu, materials}}` | `max_level`, `cannot_afford`, `locked` | `put profile/base`, `spend` xu + vật liệu | atomic: thiếu 1 vật liệu → không trừ gì |
| `base_craft` | `{id}` | `{ok:true, id, n:int}` | `bad_recipe`, `cannot_afford`, `no_workshop` | `spend` nguyên liệu, `add` vật phẩm | `no_workshop` khi `base.level < 2` |
| `base_display` | `{kind?, id?}` | `{ok:true}` | `bad_id`, `not_seen`, `no_shelf` | `put profile/base/display` | `not_seen` nếu album không có |
| `base_rest` | `{}` | `{ok:true, day:int}` | `no_base`, `already_rested` | `put profile/base/bed_day`, `new_day` | hồi thể lực do scene xử lý |
| `cave_enter` | `{floor:int}` | `{ok:true, floor, anchor}` | `bad_floor`, `locked` | — | `locked` nếu chưa mở tầng |
| `cave_shortcut` | `{from, to}` | `{ok:true}` | `bad_link`, `one_way` | `put profile/flags/cave_shortcut_<id>` | lối tắt 1 chiều |
| `vehicle_unlock` | `{id}` | `{ok:true, id}` | `bad_vehicle`, `already_owned`, `locked` | `put profile/vehicles/<id>` | `locked` = chưa xong chuỗi |
| `gate_activate` | `{id}` | `{ok:true}` | `bad_gate`, `no_stone`, `already` | `put profile/gates` | cần `da_khac` trong túi |
| `gate_use` | `{from, to}` | `{ok:true, cost:int}` | `bad_gate`, `not_active`, `no_stamina`, `busy` | `spend` nội lực | `busy` khi đang hội thoại/câu đố/trên phương tiện |
| `festival_score` | `{activity, score}` | `{ok:true, stamps:int}` | `bad_activity`, `not_festival`, `capped` | `add daily/counters/festival_<act>`, `add season/stamps` | `score` bị **clamp** theo `festival.json`, không tin params |
| `stamp_buy` | `{id}` | `{ok:true, id}` | `bad_item`, `already_owned`, `cannot_afford` | `spend` stamps, `put season/claimed/shop_<id>` | hết mùa: tem mất, đồ giữ |
| `season_close` | `{}` | `{ok:true, title, summary}` | `not_end` | `put profile/titles`, `put profile/season_summary/<index>` | gọi đúng 1 lần/mùa; idempotent |

**Ba luật bổ sung cho review:**
1. **Không action nào nhận `level`, `opened`, `price`, `score` từ params để ghi thẳng.** `festival_score` là ví dụ xấu nhất nếu làm ẩu: client gửi `score: 999999`. Phải clamp theo luật trong data + trần ngày.
2. **Mọi action trả lỗi phải có test**, không chỉ happy path (xem §9).
3. **Action mới phải được đăng ký ở đúng nơi sở hữu** (`BaseActions.register(service)` gọi từ `CoreWiring`), không nhét vào `SceneRebuilder`.

### 7.1 Ba điểm treo của đặc tả Album/Nhật ký — chốt (v2.6)

Nguồn: `docs/R1-ALBUM-DIARY-SPEC.md` §0.1. Mỗi điểm ghi kèm phương án **đã loại**, để lần sau không mở lại.

| # | Điểm | Chốt | Phương án đã loại (và vì sao) |
|---|---|---|---|
| **D-ALB-1** | Tab Tem: "6 tem mùa" hay "8 tem cột mốc" trong R1 | **8 tem cột mốc.** 1 mục mở sẵn (`tem_khai_so`) + 7 mục dẫn xuất (`album_tem_sync`) → **8/8 mở được trong R1**. Tem mùa **dời R3** cùng `season_close`, không bỏ: khi R3 xong tab Tem = 14 mục, vẫn đạt ≥ 8 | (a) *Giữ 6 tem mùa*: chỉ 1 mục mở được (mùa đang chơi), 5 mục chết tới ~175 ngày → vi phạm "không mục chết" và A7; (b) *6 tem mùa + 2*: vẫn 5 mục chết, chỉ đủ số mà không đủ đường mở |
| **D-ALB-2** | AC-06.4: luật id cho tab Tem | **Tách 2 nhóm.** 4 tab vật phẩm: id ∈ `Items` ∪ `materials` ∪ `pages` ∪ loot. Tab `tem`: `tem_` + đúng 8 id `AlbumRules.STAMPS`. Cả hai nhóm vẫn đi qua `DataStore.problems()` | (a) *Giữ câu cũ cho mọi id*: tab Tem **không thể pass** (tem không nằm trong items/materials) → buộc SWE phải nhét tem giả vào `Items.DATA`, tạo dữ liệu rác; (b) *Miễn kiểm id cho tem*: mất cổng chống id rác/typo, đúng thứ AC-06.4 sinh ra để chặn |
| **D-ALB-3** | Tên + chữ ký 2 action mới, path bộ đệm | `album_see` (4 nhóm, **từ chối** `kind=tem`), `album_tem_sync {}` → `{granted}`, `diary_note {key,args}` → `{stored}`, `diary_write {}` → rollover; path `profile/diary_day`. `WRITABLE` thêm đúng 1 mục `profile/diary_day` | (a) *Giữ `diary_write {key,args}` như cũ*: handler vừa ghi lịch sử vừa nhận từng sự kiện → không chọn được "1 dòng/ngày" (AC-08.1) mà không tự merge trong handler, và mất chỗ chứa sự kiện thua priority; (b) *Nhét bộ đệm vào `profile/diary` như dòng tạm*: lịch sử và "hôm nay" lẫn nhau, `keep:30` đếm cả dòng chưa chốt, save/migration phải lọc — hai nguồn sự thật cho một câu hỏi; (c) *Cho `album_see` nhận `kind=tem`*: mở đường cho hook ghi tem sai mốc, trong khi tem chỉ được **suy ra** từ state |

> Hệ quả cho review PR: bất kỳ PR nào thêm `kind=tem` vào `album_see`, hoặc để `diary_write` nhận `key/args`, đều bị trả lại — không phải "linh hoạt", mà là mở lại 2 quyết định trên.

---

## 8. Kế hoạch thực thi

### 8.1 R1 — Nền & Sổ tay (6 tuần)

**Trạng thái bước (15/11/2026, tại `main` @ `330ce43`):** **17/17 bước ✅ xong, đã push** (CI GitHub **28 run**: 20 xanh, 8 đỏ — 1 đỏ chủ đích `27ea332` + 5 đỏ 15/11 đóng ở `baff801`: flake `test_story_soi`, cổng README/min_tests lệch số giữa chuỗi W1.12, cổng P7 `Enemy.gd` > 1.500 dòng; 1 đỏ cổng docs tại `7c8f239` đóng ở `f11479d`; 1 đỏ flake `test_story_soi` tại `550aa2f` — **gốc flake đã sửa đóng ở `16e7881`**; 3 run cuối đều xanh 5/5: `50b2d9b` — run `43696945323`, `47e4789` — run `43697899730`, `330ce43` — run `43699285921`; `min_tests.txt` = **1.220**, cổng local tại `330ce43`: `TESTS PASSED: 1220 run, 0 failed, 0 skipped`). Chi tiết bước 11–15 (làm xong 15/11):
- **11** `c832462` — `album.json` **40 mục** (5 tab × 8), `AlbumRules` **17 event**, `STAMPS` 8, handler `album_see`/`album_tem_sync`.
- **12** `433cc0e` — `AlbumPanel` **6 tab** (5 nhóm + Nhật ký) + nút Book HUD (`GameHUD.gd:154`), 13 test panel.
- **13** `a542aa4` — hook **10 điểm chèn + 1 dẫn xuất** qua một cửa `AlbumActions.note()`; tem dẫn xuất mỗi `new_day` (`WorldPulse` gọi `album_tem_sync`); guard AC-07.3 (`test_album_guards.gd`, 3 grep).
- **14** `effba17` — `diary.json` **9 mẫu** sự kiện, `diary_note`/`diary_write`, rollover 6:00 mỗi `new_day`, giữ **đúng 30** dòng (`keep: 30`).
- **15** `6d279ee` — `SaveGame` **VERSION 5** (album + diary) + ma trận migration test (`test_save_v5.gd`).
- `baff801` — `Enemy.gd` 1.499 dòng, về dưới ngưỡng P7 (1.500), CI xanh trở lại.
- Cuối ngày: `bf7f431` (`_ui_menu_active()` coi Album đang mở là UI menu + test khóa) và `7c8f239` (nút **"Mở Album"** trong Sổ tay tab Bộ sưu tập — đóng Sổ tay rồi mở Album; Album có 2 cửa vào). +2 test; sau đó `550aa2f` port 20 test adversarial từ QA (save v5 5 + album 9 + diary 6) → `min_tests` **1.211**, rồi `b6ee501` +2 test khóa grep guard (F3 verdict c) → `min_tests` **1.213** (mốc lịch sử tại `b6ee501`), rồi `16e7881` **sửa gốc flake `test_story_soi`** (engine physics delta của `move_and_slide`, không phải `0.05` của `_tick`) + `88a7621` port 7 test `adv_guards` từ QA → `min_tests` **1.220** + `7fbf5ee` firefly `BACK_SPRING` 5→12 + `50b2d9b` archery pin rng seed 2 (3 flake đóng gốc — PRD §12.4), rồi `47e4789` docs PRD v2.13, cuối cùng `330ce43` **fix HUD AC-03B.4** (3 file: `GameHUD.gd` `GAP` 24→96 + `ACTION_STEP` 110→104, `game/CombatHUD.gd` `EDGE` 12→50 — dịch vòng 15 đĩa 38 px chéo, `tools/MeasureHudDiscs.gd` mở rộng đo rect thật: jump 96/200, interact 96/96, joystick 96 trái, nearest disc 6.4 px, failures 0; 2 file UI nằm trong danh sách 4 file của AC-03B.5 — file thứ ba là tool đo; đĩa heal cách panel thẻ nhiệm vụ ~2,5 px, không chồng nhưng sát — xem PRD AC-03B.4).

3 tool đo mới là **cổng đứng**: `tools/MeasureHudDiscs.gd` (HUD 15 đĩa), `tools/CheckNpcBikes.gd` (xe NPC trên đường), `tools/CheckFloraOnRoads.gd` (cây trên đường) — chi tiết ở PRD §12.4.

| Thứ tự | Gói việc | File chạm | Phụ thuộc | Cổng ra |
|---|---|---|---|---|
| 1 | `git gc` + xoá `.superpowers/sdd/base` | — | — | `.git` < 200 MB; `git status` sạch |
| 2 | `ParseCheckAll.gd` + job `data` | `tools/` | — | parse 0 fail; `problems() == []` |
| 3 | CI 5 job | `.github/workflows/ci.yml` | 2 | AC-03.1→03.6 |
| 4 | `fetch_assets.ps1` + repo GitLab + tag `assets-v1` | `tools/`, GitLab | — | clone khô chạy được (AC-01.5) |
| 5 | `asset_census.py` → `ASSET-OPT.md` | `tools/`, docs | 4 | bảng census đầy đủ |
| 6 | Tối ưu M1→M4 | `export_presets.cfg`, import, generator LOD | 5 | APK ≤ 1,0 GB; SSIM ≥ 0,98 |
| 7 | Tách S1 camera | `SceneRebuilder`, `camera/CameraRig.gd` | 3 | test xanh; golden path đạt |
| 8 | Tách S2 assembly | `world/SceneAssembly.gd` | 7 | như trên |
| 9 | Tách S3 interaction + S4 wiring | `ui/`, `core/` | 8 | như trên |
| 10 | Sửa doc drift D3–D6 | `README.md`, plan6 | — | AC-05.2→05.5 |
| 11 | Album: data 40 mục + `AlbumRules` (17 event, `STAMPS` 8) + `AlbumActions` (`album_see`, `album_tem_sync`) | `assets/data/album.json`, `core/` | 2 | AC-06.2/06.4/06.5, AC-07.5 |
| 12 | Album UI 6 tab (bàn giao @UI-Designer) | `ui/AlbumPanel.gd` | 11 | AC-06.1→06.3, 06.6 |
| 13 | Hook 5 nguồn qua **một cửa** `AlbumHooks.note()`; tem dẫn xuất | câu cá, hoa, côn trùng, hòm, `AlbumActions` | 11 | AC-07.1→07.4 |
| 14 | Nhật ký: `diary.json` 9 mẫu + `diary_note`/`profile/diary_day`/`diary_write` | `core/`, `assets/data/diary.json` | 11 | AC-08.1→08.5 |
| 15 | Save v5 + migration | `SaveGame.gd` | 11,14 | AC-09.1→09.4 |
| 16 | Golden path domain | `tools/verify/CheckGoldenPath.gd` | 3 | AC-04.4, Phụ lục A |
| 17 | **W1.8 HUD chạm** (bàn giao @UI-Designer) | **4 file**: `GameHUD.gd`, `CombatHUD.gd`, `ui/MapPanel.gd`, `HudRadialLayout.gd` | 3 | nút ≥ 88 px logic (= 44 dp); có nút Nhảy + `E`; vòng chiêu touch: **đủ 15 đĩa 90 px quanh orb** (2 vòng cung `RINGS` ở `7fb15be`), bàn phím ẩn cả vòng (AC-03B.3, phương án (a)) |

**Phạm vi W1.8 — chốt 4 file, không phải 3.** Đường kính nút hành động **không** nằm trong `GameHUD.gd`; nó là `HudRadialLayout.gd:9 const BUTTON := 60.0`, và `ring_position()` trừ `BUTTON * 0.5` để căn tâm — sửa số ở call-site `GameHUD.gd:402–404` sẽ **lệch vòng chiêu**. Vì vậy phải sửa hằng trong `HudRadialLayout.gd`. Ba file còn lại: `ui/MapPanel.gd:36 RAIL_BTN := 42.0`, `CombatHUD.gd` (bản 15 đĩa của `7fb15be`: `RINGS` 2 vòng, đĩa 90 px, `SLOT_SIDE` về lại như cũ), `GameHUD.gd` cho nút `E`/Nhảy và khoảng cách mép (`GAP` cho cụm hành động — 24 lúc chốt W1.8, nay **96** sau `330ce43`; `TOUCH_EDGE := 96.0` = 48 dp cho joystick). `project.godot` **không đổi** (`aspect` đang là mặc định `keep`; đổi sang `expand` vẫn khớp chiều cao nên không cứu được gì). `TouchButton.gd` không cần sửa — nó lấy kích thước từ tham số `diameter`.

**W1.8d — hoàn tác phương án A (15/11/2026, theo yêu cầu Thuong).** Phương án A ở `b873abc` (5 đĩa vòng + nút "…" + trang 9 chiêu) đã **hoàn tác**: trả `game/CombatHUD.gd`, `game/HotbarSlot.gd`, `tests/test_skill_hud_access.gd`, `tools/MeasureHudDiscs.gd` về bản 2 vòng cung 15 đĩa của `7fb15be` (inner 5 chiêu bước 52°, outer 9 glyph bước 26°, đĩa 90 px, orb `ORB_R 57.4`), xoá `game/HudMoreButton.gd`; `GameHUD.gd` đưa Nhảy/E về miệng cung như `7fb15be` (giữ lại fix `MapPanel.open()`), `tools/verify/CheckHud.gd` bỏ hết kiểm tra trang/nút "…". Lý do: trong lúc chơi cần mọi chiêu ngay một chạm; giấu 9 chiêu sau trang thêm thao tác vô dụng. Đánh đổi được chấp nhận (như ghi ở W1.8c): cụm 490×490 = 26% canvas, Nhảy/E nằm trong miệng cung. Số đo mới (`tools/MeasureHudDiscs.gd`, bản 15 đĩa): 15 đĩa (13 hiện + 2 `EXTRA_DISCS` khi học), nhỏ nhất 90 px = 45 dp, `failures: 0` khi chạy.

**Điểm không thể đảo ngược của R1:** bước 4 (asset rời repo). Làm sai thứ tự (tối ưu trước khi có census, hoặc tách file trước khi có CI) sẽ mất nhiều thời gian hơn.
**Việc có thể cắt nếu căng:** W2.9 (chụp ảnh) — Should, cắt sang R2 không ảnh hưởng AC Must.

**Hoãn khỏi R1 (chốt 14/11/2026, theo đặc tả Album/Nhật ký):**

| Việc | Dời tới | Vì sao an toàn |
|---|---|---|
| 6 **tem mùa** (tab Tem 8 → 14) | **R3**, cùng `season_close` + chợ tem | R1 chỉ mở được 1/6 (mùa đang chơi) → 5 mục chết. Khi R3 xong mới có mốc chốt mùa để cấp tem |
| Ảnh 160×120 cho 40 mục album (`tools/CaptureAlbum.gd`) | **R2** (cùng W2.9 chụp ảnh) | `art: ""` → UI vẽ khung giấy + tên; **không** chặn AC-06.3 |
| Gate đêm cho bướm (`SceneRebuilder.gd:3614`) | **R2** nếu có ai sửa vòng lặp đó | R1 dùng đúng thực tế "bướm bay cả đêm" làm `buom_dem`; nếu gate đêm thì phải thêm nguồn khác cho `buom_dem` — ghi ở rủi ro R2 của đặc tả |
| Bắt côn trùng (cơ chế bắt) | **không làm** | Repo không có cơ chế bắt; "thấy là ghi" đã đủ 8 mục, thêm cơ chế bắt là tính năng mới ngoài R1 |

### 8.2 R2 — Thế giới sâu (10 tuần)

| Thứ tự | Gói việc | Phụ thuộc | Cổng |
|---|---|---|---|
| 1 | `base.json` + `BaseRules` + `BaseActions` | R1 | AC-11.3/11.4/11.6 |
| 2 | `crafts.json` + `CraftRules` + `base_craft` | 1 | AC-12.3/12.4/12.5 (không còn vật liệu chết) |
| 3 | `TreeHouse.gd` 5 cấp + `BasePanel` | 1 | AC-11.1/11.2/11.5 |
| 4 | Tủ trưng bày + giường + bản đồ kho báu | 3 | AC-13.x, AC-14.x |
| 5 | Bạn bè ghé chơi | 3 | AC-15.x |
| 6 | Save v6 + migration | 1,2 | AC-16.x |
| 7 | **W4.1** `puzzles.json` 5 bậc + sửa `resolved_tier` | R1 | AC-17.4/17.5 — **làm trước mọi mini-game** |
| 8 | 4 mini-game đợt 1 | 7 | AC-17.1→17.3, 17.6 |
| 9 | 4 mini-game đợt 2 | 8 | như trên |
| 10 | Hòm Huyền thoại (chuỗi 3) | 9 | AC-18.x |
| 11 | Hang tầng 2 (generator `--floor 2`) | 7 | AC-19.x |
| 12 | Hang tầng 3 + 2 bẫy | 11 | AC-20.x |
| 13 | Bọn săn kho báu lậu | 11 | AC-21.x |

**Vì sao W4.1 trước tất cả:** nếu làm 8 mini-game trước rồi mới sửa tier, phải sửa 8 bộ test + 8 cảnh; làm trước là 1 commit + 1 test.

### 8.3 R3 — Mùa hè trọn vẹn (7 tuần)

| Thứ tự | Gói việc | Phụ thuộc | Cổng |
|---|---|---|---|
| 1 | `VehicleHost` interface + `VehicleRules` + `vehicles.json` | R2 | test interface |
| 2 | Diều lượn (rủi ro thấp nhất, không đụng nước) | 1 | AC-23.x |
| 3 | Thuyền thúng | 2 | AC-24.x |
| 4 | Cân đẩu vân (thay chiêu Bay + migration tặng) | 2 | AC-25.x, E30 |
| 5 | 5 cổng + `GateRules` + `Gate.gd` | 4 | AC-26.x |
| 6 | Xe đạp địa hình (nâng cấp, không refactor) | 5 | AC-22.x |
| 7 | Save v7 + migration | 1 | AC-16 mở rộng |
| 8 | `festival.json` + `FestivalRules` + 4 hoạt động thi | 5,6 | AC-27.1→27.3, 27.5 |
| 9 | Chợ tem + `stamp_buy` | 8 | AC-28.x |
| 10 | Tổng kết mùa + danh hiệu + `season_close` | 9 | AC-29.x |
| 11 | Chuyển mùa giữ tiến trình | 10 | AC-27.4, AC-29.3 |
| 12 | Golden path mở rộng + chạy release | tất cả | S8, S9 |

**Điểm chốt:** bước 6 (xe địa hình) **không** refactor `Bicycle.gd` — chỉ thêm biến thể trong `vehicles.json` + `BikeRules` tham số hoá độ dốc/tốc độ. Nếu `BikeRules` hiện hardcode, đó là thay đổi nhỏ có test, không phải viết lại.

### 8.4 Ước lượng & buffer

| Release | PRD | Kỹ thuật (tài liệu này) | Chênh lệch | Lý do |
|---|---|---|---|---|
| R1 | 6 tuần | 6 tuần | 0 | asset + CI + tách file + B |
| R2 | 10 tuần | 10 tuần | 0 | C 4 + D 6 |
| R3 | 7 tuần | 7 tuần | 0 | E 4 + F 3 |

Không thêm tuần, nhưng **đổi thứ tự bên trong**: R1 dồn 5 việc nền vào 3 tuần đầu, B vào 3 tuần sau. Nếu asset vượt 3 tuần, **cắt W2.9 và chụp ảnh**, không cắt CI.

---

## 9. Chiến lược test

### 9.1 Bốn tầng

| Tầng | Cái gì | Ở đâu | Chạy khi |
|---|---|---|---|
| **T1 Rules** | hàm thuần: generate/verify, cost, can_upgrade, clamp | `tests/core/test_<x>_rules.gd` | mỗi push (CI) |
| **T2 Contract** | handler: ok/error/events/atomic, **mọi mã lỗi** | `tests/core/test_<x>_actions.gd` | mỗi push |
| **T3 Data** | `DataStore.problems() == []`, id tham chiếu tồn tại | `tests/core/test_data.gd` | mỗi push |
| **T4 Golden/Perf** | 12 mục + FPS + A/B | `VerifyGame --only=golden` | mỗi phase/release |

### 9.2 Quy ước viết test (bắt buộc)

- **Mỗi Rules**: tối thiểu 1 test determinism (cùng seed → cùng kết quả) + 1 test biên + 1 test input rác.
- **Mỗi handler**: happy path + **từng mã lỗi** + 1 test atomic (thiếu 1 nguyên liệu → state không đổi) + 1 test "params giả" (gửi `level:99`, `score:99999` → bị bỏ qua/clamp).
- **Mỗi migration**: dùng ma trận §ADR-05.
- **Tên test**: `test_<hành_vi>_<điều_kiện>` (ví dụ `test_base_upgrade_missing_one_material_changes_nothing`), không `test_1`, `test_2`.
- **Không test qua scene** nếu Rules đã đủ; scene test chỉ khi AC ghi `[G]`.

### 9.3 Ngân sách thời gian test

Hiện 1.189 test chạy tuần tự; `test_parallel.py` chia shard. Sau D (+9 mini-game × 2 test/kind + cave + traps) ước **+250–350 test** [ước lượng: 8 kind × ~25 + cave 40 + traps 20]. Với 4 shard, mục tiêu CI vẫn < 10 phút. Nếu vượt: tăng shard lên 6 trước khi cắt test.

### 9.4 Điều **không** làm

- Không viết test cho code cũ không đụng (trừ khi nó là hàng rào cho thay đổi mới).
- Không mock `LocalService` — dùng `request_now` (đã có cho test).
- Không test UI pixel; UI do `[G]` + ảnh chụp.

---

## 10. Rủi ro kỹ thuật

| # | Rủi ro | Dấu hiệu sớm | Giảm thiểu | Rollback |
|---|---|---|---|---|
| K1 | Tách `SceneRebuilder` gây hồi quy ngầm | test xanh nhưng golden fail | 1 commit/bước, golden sau mỗi bước | revert commit đó |
| K2 | `fetch_assets` hỏng giữa chừng, asset nửa vời | import báo thiếu file | ghi `.asset-version` **sau** khi verify; giải nén vào thư mục tạm rồi move | xoá `assets/`, tải lại |
| K3 | Tối ưu asset làm mờ cảnh đêm | SSIM < 0,98 ở cảnh hang | hoàn nguyên theo nhóm file, ghi ngoại lệ | git checkout file import |
| K4 | APK không xuống ≤ 1,0 GB | sau M4 vẫn > 1,1 GB | fallback chia pack (cần duyệt) | giữ APK 1,2 GB, ghi rõ lý do |
| K5 | 9 mini-game trùng cơ chế, nhàm | playtest 3 người sau đợt 1 | mỗi kind 1 cơ chế khác (kéo/xoay/cân/ánh sáng/xếp/đẩy) | cắt 1 kind, không thêm bù |
| K6 | `PlayerController` + camera vỡ khi thêm phương tiện | camera xuyên địa hình, nhân vật kẹt | làm sau S1 (camera đã tách); mỗi phương tiện 1 Rules | tắt phương tiện bằng cờ trong `vehicles.json` |
| K7 | Save v7 hỏng save người chơi thật | migration test đỏ | ma trận 16 tổ hợp; `.bak`; không đổi nghĩa khoá | phát hành hotfix đọc cả v6/v7 |
| K8 | CI vượt 10 phút | job > 8 phút | shard 6; cache Godot; tách job data | nới ngưỡng có ghi chú, không bỏ test |
| K9 | GitLab instance mất/không truy cập | `fetch_assets` 404 | manifest + SHA256; bản gốc trên máy dev; mirror GitHub Release làm dự phòng | chuyển mirror |
| K10 | Phình phạm vi giữa chừng | PR thêm tính năng ngoài §5 PRD | OUT list là chốt; mọi thêm phải sửa PRD | từ chối PR |

---

## 11. Ba câu đã chốt 14/11/2026 (MausBot research + khóa thay người dùng)

### Q1 — Thiết bị Android tham chiếu? — **ĐÃ CHỐT 14/11/2026**

**Chốt:** **Xiaomi Redmi Note 11 (Snapdragon 680 / Adreno 610, 6 GB RAM, 1080p)** làm mốc QC chính — GPU yếu nhất trong dải SD 6xx/7xx, máy đó ổn thì cả dải ổn; **Samsung Galaxy A52 (Snapdragon 720G)** làm mốc phụ. Không có đúng model thì đo trên máy thật gần nhất trong dải SD 6xx/7xx mà người dùng đang có; ghi model + GPU vào `docs/ASSET-OPT.md` trước khi đo M3, dùng đúng máy đó cho mọi lần đo.
*Lý do khóa:* ngưỡng "FPS không giảm quá 5%" và "APK ≤ 1,0 GB" chỉ có nghĩa khi gắn với một máy. Chọn GPU yếu nhất trong dải tầm trung phổ biến để số đo an toàn cho cả nhóm (Galaxy A dẫn đầu thị trường nhờ A series, Redmi Note ngay sau — SAG/Counterpoint, tra 14/11/2026).

### Q2 — Phát hành APK hay AAB? — **ĐÃ CHỐT 14/11/2026**

**Chốt:** **AAB cho cửa hàng, APK cho QC/sideload**; ngưỡng 1,0 GB áp cho **dung lượng tải về** (AAB split theo ABI/ngôn ngữ), không phải file AAB thô. Store không có lựa chọn khác — Google Play từ chối APK của app mới từ 8/2021 (Play Console Help, tra 14/11/2026). Tách 2 preset: `Android Store` (AAB) + `Android QC` (APK); cấu hình lệch `export_format="aab"` / `export_path=".apk"` sửa ở W1.
*Lý do khóa:* hai định dạng cho hai con số; mỗi kênh một preset để không đo nhầm.

### Q3 — Nếu sau tối ưu vẫn > 1,0 GB thì sao? — **ĐÃ CHỐT 14/11/2026**

**Chốt:** **chia pack theo vùng** (base + 3 vùng địa lý, tải khi vào vùng lần đầu) qua Play Asset Delivery — từng pack tới 1,5 GB, tổng on-demand tới 30 GB (Play Console Help, tra 14/11/2026), thừa sức cho mục tiêu 1,0 GB. Chấp nhận thêm ~1 tuần ở R1 và một màn hình "đang tải vùng". **Chỉ làm nếu số đo thật ở W1.3 vẫn vượt**; không làm trước.
*Lý do khóa:* quyết định **kiến trúc runtime** (streaming, kiểm tra thiếu asset, UI) đã chốt trước — W1.3 đo xong là triển khai hoặc bỏ ngay, không chờ duyệt lại. Không vượt: phát hành ở mức đo được, ghi rõ.

---

## 12. Definition of Done & checklist review PR

### 12.1 Một PR chỉ được merge khi

- [ ] Đúng PRD (US/AC tương ứng), không thêm phạm vi ngoài §5.
- [ ] Theo P1–P9: Rules thuần, handler thuần, không ghi state ngoài service, data-driven, save additive, `SeededRng`, file ≤ ngưỡng.
- [ ] Có test cho **mọi** nhánh lỗi của handler; Rules có test determinism + biên.
- [ ] `DataStore.problems() == []`; bảng mới có `_x_problems()`.
- [ ] CI xanh, đọc stdout `TESTS PASSED: N run, 0 failed` với `N ≥ 1.189`.
- [ ] Nếu chạm `SceneRebuilder`/`PlayerController`/camera/save: `VerifyGame --only=golden` đạt + ảnh.
- [ ] Không file mới > 800 dòng; không file cũ tăng quá 50 dòng mà không có lý do.
- [ ] Không đụng `assets/` nội dung nghệ thuật, `artifacts/`, `video/`.
- [ ] Commit message nói **vì sao**, không chỉ "fix".

### 12.2 Tôi sẽ trả lại PR ngay (không cần đọc hết) khi

- Handler ghi `core.data` trực tiếp, hoặc UI gọi `apply`.
- `randi()`/`randf()` trong `core/`.
- Thêm khoá save mà không bump version hoặc không có test migration.
- Hardcode giá/id trong `game/`.
- Test chỉ có happy path cho một action có ≥ 2 mã lỗi.
- Sửa `gen_world.py`/`gen_transit.py`.

---

## 13. Bàn giao

| Bên | Việc tiếp theo | Đầu vào từ tài liệu này |
|---|---|---|
| **@SWE-Builder** | R1 **đủ 17/17 bước có code** và đã push (`c832462`…`baff801` + `bf7f431`/`7c8f239` cuối ngày, rồi `98eaf9f` fix diary F1 + `550aa2f` port 20 test adversarial từ QA + `b6ee501` 2 test khóa grep guard + `16e7881` sửa gốc flake `test_story_soi` + `88a7621` port 7 test `adv_guards` + `7fbf5ee` firefly + `50b2d9b` archery seed + `330ce43` **HUD AC-03B.4**: cụm nút 96 px = 48 dp khỏi cả hai cạnh) — W1.11–15 (Album data+rules, Album UI, hook, Nhật ký, Save v5) xong 15/11; test **1.220** (cổng local `330ce43`: 1220 run, 0 failed; CI `330ce43` xanh 5/5 — run `43699285921`). Còn lại: nghiệm thu `[G]` (golden path, ảnh chạm Android thật) theo PRD §12.3 | §8.1, ADR-01/02/03, `R1-ALBUM-DIARY-SPEC.md` |
| **@UI-Designer** | `UI-UX.md`: Album **6 tab** đã dựng trong code (W1.12 `433cc0e`, `game/ui/AlbumPanel.gd` + nút Book HUD + nút "Mở Album" trong Sổ tay tại `7c8f239`); BasePanel, HUD phương tiện, UI chạm mini-game, màn lễ hội/tổng kết còn lại. **W1.8 đã xong** tại `416e1bd` (hoàn tác A: 15 đĩa, xem §8.1) | §7 (contract), §5 (thư mục), §8.1, AC `[G]` |
| **@ProductSpec** | Đã xử lý xong 3 điểm (§2.1, §2.4, save v7), **đã đóng P7/AC-04.1** (mốc ≤ 3.000 dòng vật lý cuối R1 / ≤ 1.500 LOC cuối R2) và **đã đồng bộ US-03 AC với CI thật** (PRD v2.4). Còn 1 mục nhỏ đã quyết giữ nguyên: số AC nhảy 16.3 → 16.5, không đánh lại | ADR-04, §3 P7 |
| **@MausBot** | Q1–Q3 §11 **đã duyệt 14/11/2026**. Push GitHub + chạy Actions thật **đã xong**: 8 run tại `416e1bd` (7 xanh + 1 đỏ chủ đích) — điều kiện "2 lần chạy thật" của AC-03.5 đã đủ | — |

**Trạng thái (15/11/2026):** spec đã khép — PRD **v2.14**, `UI-UX.md` đã đồng bộ **6 tab**; R1 **đủ 17/17 bước có code**, push `main` @ `330ce43` — hạ tầng bước 1–10, 16, 17 + W1.11–15 (`c832462`/`433cc0e`/`a542aa4`/`effba17`/`6d279ee`/`baff801`) + cuối ngày `bf7f431`/`7c8f239` (UI menu + nút "Mở Album") + `98eaf9f` (fix diary F1) + `550aa2f` (port 20 test adversarial từ QA) + `b6ee501` (2 test khóa grep guard) + `16e7881` (sửa gốc flake `test_story_soi`) + `88a7621` (port 7 test `adv_guards`) + `7fbf5ee` (firefly `BACK_SPRING` 5→12) + `50b2d9b` (archery pin rng seed 2) + `47e4789` (docs PRD v2.13) + `330ce43` (HUD AC-03B.4 — cụm nút 96 px = 48 dp khỏi cả hai cạnh; `GAP` 24→96, `ACTION_STEP` 110→104, `EDGE` 12→50; 2 file UI trong danh sách 4 file của AC-03B.5 + tool đo mở rộng); test **1.220** (`min_tests.txt` = 1.220 = 1.213 + 7 test `adv_guards` ở `88a7621`; cổng local `330ce43`: `1220 run, 0 failed, 0 skipped`; CI **28 run**: 20 xanh, 8 đỏ — mọi đỏ đã đóng, 3 run cuối đều xanh 5/5, `330ce43` — run `43699285921`). 3 lỗi người chơi 15/11 đã sửa (`532dfc5` HUD hoàn tác A, `df05802` xe NPC, `416e1bd` cây trên đường) kèm 3 tool đo đứng — xem PRD §12.4. Cả 5 gate đã được @Architect chạy lại trên clone sạch ngày 14/11 — số liệu ở PRD AC-03.4. **Chưa export.**

**Nhật ký sửa đổi**

| Bản | Ngày | Sửa gì | Vì sao |
|---|---|---|---|
| v1.0 | 2026-11-14 | Bản đầu | — |
| v1.1 | 2026-11-14 | Đơn vị dòng: **153.484 dòng vật lý / 136.204 LOC**; `SceneRebuilder` **5.605** (không phải 4.967); `Transit` **1.643** (không phải 1.507); AC-04.1/P7 ghi rõ đơn vị LOC | Đo lại: `Measure-Object -Line` đếm dòng **không rỗng**, nhưng nhãn ghi "tổng dòng". Toàn repo lệch 12% |
| v1.1 | 2026-11-14 | ADR-04: thêm cột **dòng thực chuyển** và đính chính — S1–S5 chuyển **2.729** dòng, còn **~2.876** (không phải "~2.100"), nên **không đạt 1.500 LOC trong R1** | Cộng lại dải dòng thật trong file 5.605 dòng, không dùng ước lượng |
| v1.1 | 2026-11-14 | §8.1 thêm **W1.8 HUD chạm**, chốt **4 file** (thêm `HudRadialLayout.gd`) | `BUTTON := 60.0` nằm ở `HudRadialLayout.gd:9`, sửa ở call-site sẽ lệch vòng chiêu |
| v1.1 | 2026-11-14 | Đồng bộ với PRD v2.2: Album **6 tab** | PRD v2.2 đổi "5 tab + ảnh rời" thành 6 tab, ảnh trong Nhật ký |
| v1.2 | 2026-11-14 | §8.2 dòng 12: **Album UI 6 tab** (bản cũ còn sót "5 tab") | Đối chiếu PRD v2.3 + UI-UX.md; AC-06.2 chốt 6 tab, dòng 573 là chỗ duy nhất còn lệch |
| v1.3 | 2026-11-14 | Header + §1.1 + §13: trạng thái thật sau merge — PRD v2.4, `main` @ `f6cd9f6` (merge `1d842ab`), **19 commit**, **1.429 file / 36,8 MB**, `.git` 34,4 MB sau gc; đóng 2 mục bàn giao (P7/AC-04.1, duyệt Q1–Q3) | M6 của review R1: tài liệu còn ghi "chưa commit, HEAD 81f76b6, chờ duyệt" trong khi R1 bước 1–3 đã lên `main` |
| v1.4 | 2026-11-14 | §6 thêm `profile/diary_day` + đổi "Ghi bởi" của `profile/album` (album_see 4 nhóm · album_tem_sync cho tem) và của `profile/diary` (diary_write rollover); `WRITABLE` thêm `profile/diary_day`. §7 thêm `album_tem_sync`, `diary_note`, đổi chữ ký `diary_write` thành `{}` (rollover), `album_see` từ chối `kind=tem`. Mới §7.1 chốt 3 điểm treo (D-ALB-1/2/3) kèm phương án đã loại. §8.1 cập nhật bước 11/13/14 + bảng **hoãn khỏi R1**. Header/§13 → PRD v2.6 | Đặc tả `R1-ALBUM-DIARY-SPEC.md` (644 dòng): AC-08.1 cần bộ đệm ngày (mảng 30 dòng không giữ được "hôm nay"); tem cột mốc cần action dẫn xuất; `diary_write {key,args}` cũ trái "1 dòng/ngày" |
| v1.5 | 2026-11-15 | Header + §1.1 + §8.1 + §13: trạng thái thật tại `main` @ `416e1bd` — hạ tầng R1 bước 1–10, 16, 17 xong & push (CI 8 run: 7 xanh + 1 đỏ chủ đích; test `1.114 run, 0 failed`); bước 11–15 đang làm, chưa có code; 3 tool đo mới (`MeasureHudDiscs`, `CheckNpcBikes`, `CheckFloraOnRoads`) là cổng đứng | Đồng bộ docs theo HEAD sau 3 fix người chơi 15/11 (xem PRD §12.4); câu "R1 bước 1–3 đã gộp `1d842ab`" đã cũ |
| v1.6 | 2026-11-15 | Header + §1.1 + §8.1 + §13: trạng thái thật tại `main` @ `7c8f239` — R1 **đủ 17/17 bước có code**; W1.11–15 xong 15/11 (`c832462` album 40 mục + rules 17 event, `433cc0e` panel 6 tab + nút Book, `a542aa4` hook một cửa + guard, `effba17` nhật ký 9 mẫu + rollover, `6d279ee` save v5, `baff801` P7; cuối ngày `bf7f431`/`7c8f239` +2 test UI album); test `1.114` → **mốc cuối chuỗi W1.11–15** theo `min_tests.txt` (local `7c8f239`: 0 failed; CI `baff801`: 1048 + 141 skipped = 1.189, run `43688092533` xanh; 16 run: 10 xanh, 6 đỏ đã đóng) | W1.11–15 đã push `main` nhưng docs v1.5 vẫn ghi "đang làm, chưa có code" — lệch sự thật (nhiệm vụ docs-only 15/11 của @ProductSpec) |
| v1.7 | 2026-11-15 | Header + §1.1 + §8.1 + §13: số test **1.213** (= mốc W1.11–15 + 20 test adversarial port từ QA ở `550aa2f`: `test_adv_save_v5.gd` 5 + `test_adv_album.gd` 9 + `test_adv_diary.gd` 6 + 2 test khóa grep guard ở `b6ee501`), HEAD đo `b6ee501`, file tracked 1.454, 54 commit; CI 22 run (14 xanh, 8 đỏ): `550aa2f` **đỏ** flake `test_story_soi` (run `43691118529`), `1e481cc` **xanh 5/5** (run `43691221019`: 1070 run + 141 skipped = 1.211, 0 failed), `b6ee501` **xanh 5/5** (run `43692322110`: 1072 run + 141 skipped = 1.213, 0 failed) | SWE-Builder port test adversarial + push tiếp `main` (`98eaf9f`/`550aa2f`/`1e481cc`/`b6ee501`) mà docs v1.6 vẫn ghi số test cũ — lệch sự thật (nhiệm vụ docs-only 15/11 của @ProductSpec) |
| v1.8 | 2026-11-15 | Header + §1.1 + §8.1 + §13: số test **1.220** (= 1.213 + **7 test `adv_guards` port từ QA ở `88a7621`**), HEAD đo `50b2d9b`, file tracked 1.455, 60 commit; thêm chuỗi `16e7881` (sửa gốc flake `test_story_soi`: `move_and_slide` chạy theo engine physics delta, không phải `0.05` của `_tick`) + `88a7621` + `7fbf5ee` (firefly `BACK_SPRING` 5→12) + `50b2d9b` (archery pin rng seed 2); CI **26 run** (18 xanh, 8 đỏ — mọi đỏ đã đóng): `16e7881` xanh (run `43693136371`), `88a7621` xanh (run `43693714730`), `50b2d9b` **xanh 5/5** (run `43696945323`); cổng local `50b2d9b`: `1220 run, 0 failed, 0 skipped` | Chuỗi commit cuối ngày (`16e7881`→`50b2d9b`) đẩy tiếp `main` mà docs v1.7 vẫn ghi 1.213/HEAD `b6ee501` — lệch sự thật (nhiệm vụ docs-only 15/11 của @ProductSpec, brief @PM) |
| v1.9 | 2026-11-15 | Header + §1.1 + §8.1 + §13: HEAD đo **`330ce43`** (62 commit, file tracked 1.455, `.git` 35,5 MB), thêm `47e4789` (docs PRD v2.13) + `330ce43` (**fix HUD AC-03B.4 cuối ngày, 3 file**: `GameHUD.gd` `GAP` 24→96 + `ACTION_STEP` 110→104, `game/CombatHUD.gd` `EDGE` 12→50, `tools/MeasureHudDiscs.gd` mở rộng đo rect thật — 2 file UI nằm trong danh sách 4 file của AC-03B.5, file thứ ba là tool đo, **AC-03B.5 vẫn đứng**); CI **28 run** (20 xanh, 8 đỏ — mọi đỏ đã đóng): `47e4789` xanh (run `43697899730`), `330ce43` **xanh 5/5** (run `43699285921`); test vẫn **1.220** (không thêm test) | `330ce43` (fix HUD AC-03B.4) đẩy lên `main` mà docs v1.8 vẫn ghi HEAD `50b2d9b` — lệch 1 commit (nhiệm vụ docs-only 15/11 của @ProductSpec, rework @PM) |
