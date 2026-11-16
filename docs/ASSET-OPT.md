# ASSET-OPT — Tối ưu asset mobile (W1.3)

**Trạng thái: XONG 16/11 — 0 bước chạy xong (bước 4 no-op, bước 5 bỏ theo điều kiện), get-size 985.149.030 (~0,985 GB) ≤ 1,0 GB — xem mục 5.**
**Baseline AAB: get-size total 1.762.580.018 bytes (~1,76 GB) theo Redmi Note 11 — xem mục 1.3.**
Mục tiêu W1.3: **dung lượng tải về ≤ 1,0 GB**, đo bằng
`bundletool get-size total` theo cấu hình Redmi Note 11 (arm64-v8a, xxhdpi, 409 ppi),
**không** đo APK universal trong `artifacts/release/`.

## 1. Số đo baseline (đo trực tiếp 15/11/2026)

### 1.1 Asset nguồn — `assets/` (1,99 GB, 3.629 file)

| Nhóm | File | Dung lượng |
|---|---:|---:|
| `.glb` (mesh + texture nhúng) | 1.090 | 775,7 MB |
| `.jpg` | 236 | 539,2 MB |
| `.png` | 207 | 224,3 MB |
| `.bin` (mesh hang/terrain) | 272 | 224,1 MB |
| `.res` (5 file terrain/realism) | 5 | 212,2 MB |
| `.json` (manifest/world data) | 47 | 52,1 MB |
| `.mp3` | 120 | 11,8 MB |
| khác (import/webp/gltf/md/txt) | — | ~3,1 MB |

5 file `.res`: `terrain_albedo` 57,9 + `terrain_normal` 57,7 + `terrain_orm` 56,7 +
`realism_albedo` 20,3 + `realism_pack` 19,7 (MB).

### 1.2 Sau import — `.godot/imported/` (3,89 GB)

| Nhóm | File | Dung lượng | Ghi chú |
|---|---:|---:|---|
| `*.ctex` thường (không VRAM) | 643 | 1.453,0 MB | texture chưa nén VRAM — mục tiêu số 1 |
| `*.astc.ctex` | 197 | 933,4 MB | ASTC 8bpp do `compress/high_quality=true` |
| `*.bptc.ctex` (desktop) | 197 | 933,4 MB | không vào pck Android |
| `*.etc2.ctex` | 174 | 224,4 MB | |
| `*.scn` (glb đã import) | 1.117 | 430,8 MB | |
| khác | — | 12,4 MB | |

### 1.3 Artifact hiện có

- **`artifacts/release/MuaHeNamAy.aab` = 1.795.319.153 bytes — AAB baseline** (build
  15/11/2026 22:23, debug-sign).
- **`bundletool get-size total` theo Redmi Note 11 (arm64-v8a, SDK 33, 409 ppi) =
  1.762.580.018 bytes ≈ 1,76 GB** — bundletool 1.18.3, đo trực tiếp 15/11 tối:
  `build-apks --bundle MuaHeNamAy.aab` → `get-size total --apks … --device-spec
  redmi-note11.json` (schema 1.18.x: `supportedAbis`/`screenDensity`). PM đo trên cùng
  AAB: 1.763.532.451 — chênh 0,06%. **→ phải cắt ~0,76 GB** để đạt ≤1,0 GB.
- `artifacts/release/MuaHeNamAy.apk` = **1.735 MB** (universal, số brief khớp đo thật)
- `MuaHeNamAy.pck` = 3.365 MB — khớp tổng pck ước tính: plain 1.453 + astc 933 +
  etc2 224 + scn 431 + .res/bin/json nén.
- Project đã bật `textures/vram_compression/import_etc2_astc=true`;
  import texture mẫu `characters/scholar`: `compress/mode=2` (Lossy),
  `compress/high_quality=true`, `detect_3d/compress_to=1`.

## 2. Nguyên nhân chính (theo số đo, không suy đoán)

1. **643 texture ở dạng `.ctex` thường** — không VRAM-nén. Game dựng material
   runtime (`_load_packed` từ `assets/models/…`, FoliageCards, terrain…), nên
   `detect_3d` không từng kích hoạt khi import → texture nằm trong pck dạng
   lossy/lossless, giải nén RGBA khi chạy. Đây là khối lớn nhất: 1,45 GB.
2. **`compress/high_quality=true` toàn cục** → ASTC 8bpp thay vì 6x6 (~3,56bpp):
   phần ASTC phình gấp ~2,2 lần (scholar 4096²: 21,3 MB/texture × 2 biến thể).
3. **Độ phân giải vượt nhu cầu hiển thị**: texture 4K cho nhân vật
   (`scholar_rig_texture_0.png` 17,6 MB), terrain 3×~57 MB `.res` chưa qua nén
   VRAM nào.
4. `.scn` 431 MB từ 1.090 `.glb` chưa LOD.
5. `.mp3` chỉ 11,8 MB — không đáng để xử lý (bỏ qua bitrate).

## 3. Kế hoạch (mỗi bước 1 commit, đo lại sau mỗi bước)

| Bước | Việc | Kỳ vọng giảm (ước lượng, sẽ đo lại) |
|---|---|---|
| 0 | Dọn cache mồ côi `.godot/imported/` (ctex mồ côi không được `.import` nào tham chiếu) — **không đổi asset** | giải phóng đĩa; làm rõ khối plain thật sự vào pck (đa số 643 plain ctex là cache mồ côi) |
| 1 | Batch `.import`: chuyển texture 3D trong `assets/` sang `compress/mode=2` (**VRAM Compressed** — đính chính: 2 mới là VRAM Compressed; 3 = VRAM Uncompressed) trừ UI/font; re-import toàn project | loại phần plain ctex *thật* vào pck (đo lại sau bước 0); bù lại bằng ASTC |
| 2 | `compress/high_quality=false` cho nhóm 3D (ASTC 6x6) | phần ASTC 933 → ~410 MB |
| 3 | Hạ độ phân giải theo texel density (4K→2K nhân vật, 2K→1K phụ kiện) — **không hạ dưới ngưỡng texel density đã chốt** | ~50–70% nhóm ASTC còn lại |
| 4 | `.res` terrain/realism: đóng gói ASTC hoặc hạ mẫu | ~150 MB |
| 5 | LOD `.glb` (mesh decimate) — nếu sau bước 1–4 chưa đạt ≤1,0 GB | theo đo |

Sau mỗi bước: ParseCheckAll + test 1.243 + boot smoke; bước chốt: build AAB
(arm64-v8a, gradle) rồi `bundletool get-size total` theo Redmi Note 11.

## 4. Hạ tầng (cập nhật 15/11 tối — đã đủ để build/đo)

- ✅ `ANDROID_HOME` = `C:\Users\truon\AppData\Local\Android\Sdk` (SDK 36 + cmdline-tools
  + build-tools/platform-tools) — DevOps-SRE cài 15/11, bền ở mức user.
- ✅ bundletool **1.18.3** tại `D:\Android\bundletool.jar` (chạy `version` thật).
- ✅ JDK 17 (Temurin 17.0.18).
- ✅ Debug keystore hợp lệ, **ngoài repo** — đủ cho AAB đo size; release keystore còn nợ
  cho bản phát hành thật.
- ✅ AAB baseline đã build + đo get-size (mục 1.3); `export_presets.cfg` đã đúng
  `gradle_build/export_format=1` (int enum AAB) và `export_path` đuôi `.aab`.
- ⏭️ Việc tiếp theo: chạy bước 0 → 5 theo mục 3, mỗi bước cổng ParseCheckAll +
  test 1.243 + boot smoke + đo lại `get-size total`.

## 5. Kết quả từng bước (đo thật, cập nhật liên tục)

Cách dọn cache bước 0: xoá sạch `.godot/imported/` rồi
`godot --headless --import` lại toàn project — cache sinh ra đúng những gì
được tham chiếu, không heuristic. Cổng mỗi bước: `tools/asset_opt/run_gate.ps1`
(ParseCheckAll + 1.243 test + boot smoke `tools/asset_opt/boot_smoke.gd`).

| Bước | Thay đổi | Số đo thật | Cổng |
|---|---|---|---|
| 0 | Xoá `.godot/imported` + re-import sạch | Cache **4.275 file / 4,18 GB → 3.849 / 2,96 GB** (mồ côi −506 file, −1,22 GB). Trong pck thật sự: **plain ctex chỉ 67 file / 57 MB** (đa số icon UI), scn 1.100 / 309 MB, ASTC 197 / 979 MB, ETC2 174 / 235 MB. Re-import cũng làm mới **scn cũ 430 MB → 309 MB** (cache cũ chứa bản .scn dựng bằng phiên bản import cũ) — phần giảm này đo gộp ở bước 1 vì bước 0 không build lại AAB | ✅ parse 291/0 · test 1.243/0 · smoke OK |
| 1 | 9 file texture 3D → `compress/mode=2` (grass_mask hoàn tác: texture dữ liệu đọc pixel ở `RealismGrass.gd`, nén lossy rủi ro đổi hành vi, file ~0 MB không lời) | **AAB 1.795,3 → 1.679,1 MB** (−116,2 MB, gồm scn làm mới ở bước 0); **get-size 1.727.899.956** (baseline 1.762.580.018 → **−34,7 MB**) | ✅ parse 291/0 · test 1.243/0 · smoke OK |
| 2 | 197 file `compress/high_quality` true → false. **ERRATUM (source Godot 4.7 `resource_importer_texture.cpp`): hq=false không ra "ASTC 6x6" như kế hoạch mục 3 — nó đổi định dạng: mobile ASTC 4x4 → ETC2 (RGB 4bpp/RGBA 8bpp), desktop BPTC → S3TC. Block ASTC luôn 4x4** | Mobile variants trong mirror: astc 978,8 + etc2 235,3 → **etc2 722,5 MB**. **AAB 1.679,1 → 1.227,0 MB; get-size 1.253.850.297 (~1,25 GB, −474,0 MB)**. Cấu trúc đo được xác nhận: AAB = base APK + asset-pack mirror pck (15.151 file, 2,05 → 1,60 GB sau bước); dọn tiếp 978,8 MB astc mồ côi sau export | ✅ parse 291/0 · test 1.243/0 · smoke OK |
| 3 | 153 ảnh nguồn hạ độ phân giải theo texel density (nhân vật 4K→2K, phụ kiện 2K→1K, backup gốc `artifacts/asset_opt/backup_step3/` — 8 cặp hair quaternius trùng tên nhưng đã verify cùng hash byte nên 1 bản backup là đủ) | ETC2 in-cache **722,5 → 334,5 MB (−388,0)** (Godot ghi đè tại chỗ, không phát sinh mồ côi). **AAB 1.227,0 → 970,7 MB; get-size 985.149.030 (~0,985 GB, −268,7 MB) — ĐẠT mục tiêu ≤1,0 GB** | ✅ parse 291/0 · test 1.243/0 · smoke OK |
| 4 | **KHÔNG áp (khảo sát xong)** — đo thật: terrain_*.res đã là Texture2DArray 11 layer × **2048²**, realism_*.res 16 layer × **1024²** — đúng ngưỡng texel density kế hoạch đã chốt. Hạ thêm (1024/512) vi phạm ngưỡng chất lượng; re-save cùng độ phân giải phình to hơn (lưu lossless thay WebP). Ghi chú kỹ thuật: `.res` chỉ đọc được bằng renderer thật — headless dummy trả layer null, script chạy windowed (`step4_downsample_res.gd` giữ làm tooling) | **Không đổi size** (0,985 GB giữ nguyên — mục tiêu đã đạt ở bước 3, không cần đền bù rủi ro thị giác) | ✅ không đổi asset → cổng bước 3 vẫn đứng |
| 5 | **BỎ QUA theo đúng điều kiện mục 3** ("nếu sau bước 1–4 chưa đạt ≤1,0 GB") — đã đạt 0,985 GB từ bước 3. LOD .glb cần Architect duyệt (đụng code load model), không chạy | — | — |

**KẾT QUẢ W1.3 (16/11 00:1x): baseline 1.762.580.018 → 985.149.030 bytes = −777,4 MB (−44,1%) — ĐẠT mục tiêu ≤1,0 GB** sau bước 0–3; bước 4 no-op có chủ đích, bước 5 bỏ qua theo điều kiện, audio bỏ qua theo §2.5 (chỉ 11,8 MB).

**Đính chính quan trọng từ số đo bước 0:** khối "643 plain ctex 1,45 GB" ở mục
1.2 đa số là **cache mồ côi, không vào pck** — nên kỳ vọng giảm ở bước 1 (mục 3)
phải điều chỉnh: bước 1 có tác dụng chính về VRAM runtime, place cắt size thật
là bước 2 (high_quality=false: ASTC → ETC2 trên 979 MB, xem erratum ở bảng) +
bước 3 + bước 4.
