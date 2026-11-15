# PRD — Mùa Hè Năm Ấy — Lộ trình tới Production

| | |
|---|---|
| **Dự án** | Mùa Hè Năm Ấy — game 3D thế giới mở, làng quê Việt thập niên 90 |
| **Nền tảng** | Godot 4.7.2 + GDScript, `D:\game`; phát hành Windows + Android |
| **Phiên bản PRD** | **v2.14** (đối chiếu `TECH-PLAN.md` v1.9 + `UI-UX.md` v1.3 + code CI thật; thay toàn bộ v1.1; v2.12: W2.9 "Chế độ chụp ảnh" chuyển R1 → R2 — xem §12.3) |
| **Ngày** | 2026-11-15 |
| **Tác giả** | @ProductSpec (Product Manager / BA) |
| **Trạng thái** | **Full scope A→F, spec đã khép** — R1–R3 cam kết, R4 để backlog. R1 **đủ 17/17 bước có code**, đã push `main`; code HEAD đo: **`330ce43`** (= `origin/main`; chuỗi 15/11: `bf7f431`/`7c8f239` UI album → `f11479d` README badge → `98eaf9f` fix diary F1 → `550aa2f` port 20 test adversarial QA → `1e481cc` docs UI-album → `b6ee501` +2 test khóa grep guard → `16e7881` **sửa gốc flake `test_story_soi`** → `88a7621` port 7 test `adv_guards` từ QA (→ `min_tests.txt` **1.220**) → `2e45865` docs PRD v2.12 → `7fbf5ee` firefly `BACK_SPRING` 5→12 → `50b2d9b` archery pin rng seed 2 → `47e4789` docs PRD v2.13 → `330ce43` **HUD AC-03B.4: cụm nút đẩy 96 px (48 dp) khỏi cả hai cạnh**); CI GitHub chạy thật **28 lần** (20 xanh; 8 đỏ — mọi đỏ đã đóng; 3 run cuối đều xanh 5/5: `50b2d9b` [43696945323](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43696945323), `47e4789` [43697899730](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43697899730), `330ce43` [43699285921](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43699285921)); test **1.220** (`min_tests.txt` = 1.220 = 1.213 + 7 test `adv_guards` port ở `88a7621`; cổng local tại `330ce43`: `TESTS PASSED: 1220 run, 0 failed, 0 skipped`); đo tại `330ce43` |
| **Tài liệu nguồn** | `README.md`, `CLAUDE.md`, `docs/superpowers/specs/*` (3 file), `docs/superpowers/plans/*` (12 file), `game/core/CONTRACTS.md` |

> **Quy ước số liệu:** mọi con số trong tài liệu này được **đếm/đo trực tiếp từ file**, sau commit baseline `81f76b6`; riêng AC-01.1/01.4/01.5 và US-03 đo lại tại HEAD `82469ae` (sau R1 bước 1–3); trạng thái/commit/test số đo lại tại HEAD `1e481cc` (15/11). Chỗ nào là ước lượng hoặc giả định đều ghi rõ **[ước lượng]** / **[giả định]**.
>
> **Quy ước kiểm chứng AC:** `[G]` = chạy game thật (golden path, có ảnh/log); `[T]` = test headless trong `tests/`; `[M]` = đo/đếm bằng lệnh. Theo Q3, `[G]` là cổng chính, `[T]` là cổng phụ.

> **v2.0 — changelog so với v1.1**
> 1. **Phạm vi: A + B → A→F.** Thêm C (Căn cứ), D (Hang tầng 2–3 + 9 mini-game), E (Phương tiện), F (Lễ hội cuối mùa). Không còn mục "OUT: C/D/E".
> 2. **Cấu trúc lại thành 3 release** (R1–R3) để mỗi mốc là một bản chơi được, không rời rạc; thêm R4 backlog "đủ spec" chưa cam kết.
> 3. **Q2 đổi:** asset lên **GitLab** (repo riêng) thay vì GitHub Release, kèm **tối ưu dung lượng cho mobile, không giảm chất lượng** — thêm hạng mục W1.3 và mục tiêu APK.
> 4. **Q3 đổi:** cổng QC chính là **chạy game thật**, unit test là cổng phụ. CI vẫn giữ nhưng không còn là cổng duy nhất.
> 5. **Đính chính số liệu:** test runner hôm nay trả **exit code 0** (đo 2 lần), không phải 1 như v1.1 ghi → R6 hạ mức; `plan6-story.md` là **0/16** checkbox, không phải 0/15.
> 6. **Chẩn đoán mới — "rời rạc":** 2 loại tiền tệ có nguồn nhưng **0 chỗ tiêu** (vật liệu, tem mùa), 1 cờ thời gian có sẵn nhưng **0 nội dung** (lễ hội). Đây là lý do kỹ thuật cho yêu cầu "không rời rạc".
> 7. **Ước lượng lại:** A+B từ 3 tuần (v1.1) lên **6 tuần**, vì thêm GitLab + tối ưu mobile + cổng QC chạy game thật.

> **v2.1 — đối chiếu `TECH-PLAN.md` (14/11), 4 điểm sửa** — chi tiết ở §1.8
> 1. **R12 là báo động giả** — `etc2_astc=false` chỉ nằm trong preset Windows, Android không khai báo nên mặc định `true`. W1.3 bỏ việc "sửa etc2_astc".
> 2. **AC-04.1 đã fail sẵn** — `game/world/Transit.gd` = **1.507** dòng; ghi rõ ngoại lệ và hạn hạ xuống ≤ 1.500 trong W1.5.
> 3. **`ParseCheck.gd` chỉ phủ 2 mục** (`SceneRebuilder.gd`, `game/world/`) → CI phải dùng **`ParseCheckAll.gd`** quét đệ quy toàn repo; thêm **R13**.
> 4. **Asset: chốt bundle + manifest, không LFS** trên `git.thuongh.xyz` (`glab` đã đăng nhập, không cần token mới); ngưỡng 1,0 GB tính trên dung lượng tải về (AAB cho store, APK cho QC).

> **v2.2 — đối chiếu `UI-UX.md` (14/11), 4 điểm sửa** — chi tiết ở §1.9
> 1. **Sửa quy ước đếm dòng.** Số dòng trong v2.0–v2.1 là **dòng không rỗng** nhưng ghi nhãn "tổng dòng". Số thật: **153.484 dòng vật lý / 136.204 dòng không rỗng**; `SceneRebuilder.gd` = **5.605 / 4.967**; `Transit.gd` = **1.643 / 1.507**. Mọi AC về kích thước file từ nay dùng **dòng không rỗng (LOC)** và ghi rõ đơn vị.
> 2. **AC-06.2 và AC-10.2 mâu thuẫn** ("đúng 5 tab" vs "tab Ảnh của tôi") → chốt **6 tab dọc**: 5 nhóm sưu tầm + **Nhật ký**; ảnh là **khối đầu tab Nhật ký**, không phải tab riêng. Khớp `UI-ALBUM.md` §0.
> 3. **Thêm W1.8 + US-03B — HUD chạm.** Đo từ code: nút rail 42 px, ô hotbar 58 px, nút hành động 60 px; trên máy 20:9 scale = 0,5 → **21/29/30 dp**, dưới ngưỡng 44 dp. Thiếu nút **Nhảy** và nút **E**. Đây là lỗi parity, không phải tính năng mới → vào R1.
> 4. **Đính chính số đo tài liệu:** `docs/UI-ALBUM.md` = **910** dòng (không phải 723), `JournalPanel.gd` = **426** (không phải 371), `GameHUD.gd` = **923** (không phải 843).

---

## 0. Tóm tắt cho người đọc bận

**Kết luận:** game đã đủ *nội dung* nhưng chưa đủ *vòng lặp*. Làm "tất cả" không có nghĩa là thêm thật nhiều thứ mới — nghĩa là **nối 6 vòng lặp đang đứt** và hoàn thành 5 trụ cột đã cam kết trong spec. Lộ trình dưới đây làm đúng việc đó trong **3 release, khoảng 23 tuần [ước lượng]**.

### 0.1 Ba phát hiện quyết định nội dung tài liệu này

| # | Phát hiện | Bằng chứng đo được | Hệ quả |
|---|---|---|---|
| 1 | **Vật liệu là tiền chết** | `profile/materials` có 6 loại, được cộng qua `LocalService.grant`; **0 lệnh chi** trong toàn bộ `game/core/actions/` | Cần **C (căn cứ + xưởng chế)** làm chỗ tiêu |
| 2 | **Tem mùa là tiền chết** | 3 truyền thuyết tặng tem (`cay_gao`, `dinh_thu`, `soi_dau_dan`); **không có cửa hàng mùa** nào | Cần **F (chợ tem cuối mùa)** |
| 3 | **Lễ hội có cờ, không có nội dung** | `SeasonRules` tính `festival = day >= 29`; grep `le_hoi` = **0 hit** | Cần **F**, nếu không trụ cột 5 chỉ là danh nghĩa |

### 0.2 Lộ trình 3 release

| Release | Nội dung | Thời lượng | Bản chơi được cuối release |
|---|---|---|---|
| **R1 — Nền & Sổ tay** | A (đóng gói, CI, asset mobile) + B (Album, nhật ký) | **6 tuần** | Clone mới chạy được, CI xanh, APK ≤ 1,0 GB, người chơi có bộ sưu tập + nhật ký |
| **R2 — Thế giới sâu** | C (căn cứ 5 cấp, chế đồ) + D (9 mini-game, hang tầng 2–3) | **10 tuần** | Vật liệu có chỗ tiêu, trụ cột "giải đố thay vì cày" đóng đủ, hang 3 tầng |
| **R3 — Mùa hè trọn vẹn** | E (4 phương tiện + cổng dịch chuyển) + F (lễ hội, chợ tem, tổng kết mùa) | **7 tuần** | Một mùa 35 ngày chơi trọn vẹn, tem có chỗ tiêu, tổng kết mùa có danh hiệu |

**Tổng: 23 tuần ≈ 5,5 tháng [ước lượng]** cho 1 dev + agent, có buffer 15% ở từng release. Xem cơ sở ước lượng ở §4.3.

### 0.3 Mặc định đã áp dụng 14/11/2026 (R1 đang chạy)

> **Đang áp dụng:** **R1–R3** (23 tuần, Mùa 1 production-ready, 5 trụ cột đóng đủ) là cam kết hiện tại; **R4 (đủ spec: vũ khí còn thiếu, truyền thuyết chương 2–3, mùa 2–6)** nằm trong roadmap làm backlog sau khi có người chơi thật — mọi khoảng trống đều có tên, không bỏ sót. Giữ đúng 3 quyết định đã chốt: full scope, GitLab cho asset, chạy game thật là cổng chính.

**§11 đã đóng đủ.** Q-04/Q-05/Q-06 chốt 14/11/2026 (MausBot research + khóa thay người dùng, theo quy tắc "quyết định kỹ thuật không hỏi lại người dùng"): **Q-04** mốc QC = Xiaomi Redmi Note 11 (Snapdragon 680), mốc phụ Galaxy A52 (Snapdragon 720G) · **Q-05** AAB cho store, APK cho QC — Google Play từ chối APK của app mới từ 8/2021 · **Q-06** chia pack theo vùng, chỉ khi số đo thật W1.3 vẫn vượt 1,0 GB.

---

## 1. Hiện trạng (đo lại 2026-11-14, sau baseline `81f76b6`)

### 1.1 Git & repo

| Hạng mục | Giá trị đo | Ghi chú |
|---|---|---|
| Nhánh / commit | `main` đồng bộ `origin/main`; code HEAD đo: **`330ce43`** (chuỗi sau `baff801`: `f11479d` bump README theo `min_tests.txt`, `98eaf9f` fix diary F1 QA, `550aa2f` port 20 test adversarial từ QA — `min_tests.txt`/README lên 1.211, `1e481cc` docs UI-album, `b6ee501` +2 test khóa grep guard — `min_tests.txt`/README lên 1.213, `16e7881` sửa gốc flake `test_story_soi`, `88a7621` port 7 test `adv_guards` từ QA — `min_tests.txt`/README lên **1.220**, `2e45865` docs PRD v2.12, `7fbf5ee` firefly `BACK_SPRING` 5→12, `50b2d9b` archery pin rng seed 2 — 3 flake đóng gốc, xem §12.4, `47e4789` docs PRD v2.13, `330ce43` **HUD AC-03B.4** — `GAP` 24→96 + `ACTION_STEP` 110→104 (`GameHUD.gd`), `EDGE` 12→50 (`game/CombatHUD.gd`), tool đo mở rộng — xem AC-03B.4); `81f76b6` = **baseline source**; R1 hạ tầng bước 1–10, 16, 17 gộp `main` (từ `1d842ab`); 3 fix người chơi 15/11: `532dfc5` / `df05802` / `416e1bd` (xem §12.4); W1.11–15: `c832462` / `433cc0e` / `a542aa4` / `effba17` / `6d279ee` + `baff801` (Enemy.gd về ngưỡng P7); 2 commit UI album cuối ngày: `bf7f431` (`_ui_menu_active` coi Album là UI menu) + `7c8f239` (nút "Mở Album" trong Sổ tay) | nhánh làm việc hiện tại: `main` |
| File tracked | **1.455** file, **37,1 MB** | đo lại 15/11 tại `330ce43` (330ce43 chỉ sửa 3 file sẵn có; +1 file `test_adv_guards.gd` ở `88a7621`); baseline `81f76b6`: 1.384 file / 35,1 MB; gồm `game/`, `tests/`, `tools/`, `shaders/`, `project.godot`, `SceneRebuilder.gd`, `docs/` |
| Mục chưa commit | **0** — cây sạch | đo tại `1e481cc` (máy dev còn thư mục log cục bộ `.commandcode/` không track, không thuộc repo); baseline `81f76b6` từng có 6 mục (5 tài liệu mới + `PRD.md` đang sửa), nay đã commit hết |
| Remote | `github.com/1bilstar/mua-he-nam-ay` | source; asset sẽ sang GitLab (Q2) |
| `.git` | **35,0 MB** | `git gc --aggressive` đã chạy tại `538dff6` (782 MB → 34,4 MB); đo lại 15/11 tại `baff801`: 35,0 MB (tăng nhẹ do commit mới) |
| `.gitignore` chặn | `assets/`, `android/`, `video/`, `baked/`, `artifacts/`, `node_modules/` | `git check-ignore` xác nhận từng mục |

### 1.2 Code & test

| Hạng mục | Giá trị đo | Ghi chú |
|---|---|---|
| File `.gd` | **532** | `game/` 263, `tests/` 132, `tools/` 124, root 13 |
| Tổng dòng GDScript | **153.484 dòng vật lý** — **136.204 dòng không rỗng (LOC)** | `game/` 97.056 (86.011 LOC), `tools/` 21.520 (20.016), `tests/` 22.864 (19.319), root 12.044 (10.858) |
| Hàm `func test_` | **1.220** | khớp số test chạy được (`min_tests.txt` = 1.220; đếm lại 15/11 tại `330ce43`) |
| **Chạy thật (2 lần, 14/11)** | **`TESTS PASSED: 1114 run, 0 failed`** | đo tại thời điểm baseline; sau W1.11–15 + port adversarial, CI tại `1e481cc` in `TESTS PASSED: 1070 run, 0 failed, 141 skipped` (run `43691221019`, 2 shard: 529 + 541 run) |
| **Exit code của runner** | **0** | ✅ đính chính v1.1 (ghi 1). Không tái hiện được leak RID. CI vẫn đọc stdout cho chắc |
| `assets/` | **2.042,7 MB** / **3.626 file** | không vào git |
| APK Android hiện có | **1.735 MB** (`artifacts/release/MuaHeNamAy.apk`) | pck mang cả cây asset 2 GB |
| `.superpowers/sdd/base/` | 357 file / 6,2 MB, gồm 8 bản `SceneRebuilder.gd` | rủi ro sửa nhầm bản |
| TODO/FIXME/HACK thật trong code | **0** | 20 hit grep đều là `shackle`, biến `todo`, chuỗi "to do", dữ liệu test |

**Phân rã dung lượng `assets/` (đo theo đuôi file):**

| Đuôi | Số file | Dung lượng | Ghi chú cho W1.3 |
|---|---|---|---|
| `.glb` | 1.090 | **775,7 MB** | model; nhiều mesh Meshy, ứng viên LOD + decimate |
| `.jpg` | 236 | **539,2 MB** | texture; ứng viên re-encode/giảm chiều khi texel density cho phép |
| `.png` | 207 | **224,3 MB** | UI + mask; ứng viên nén lossless/VRAM |
| `.bin` | 272 | **224,1 MB** | buffer đi kèm `.glb` |
| `.res` | 5 | **212,2 MB** | dữ liệu bake |
| `.json` | 44 | **52,1 MB** | gồm dữ liệu bake lớn; `assets/data` chỉ 116 KB |
| `.mp3` | 120 | 11,8 MB | audio, dư địa bitrate |

**File lớn nhất (nợ kỹ thuật)** — cột "LOC" = dòng không rỗng, đơn vị dùng cho mọi AC kích thước file:

| File | Dòng vật lý | LOC | KB |
|---|---|---|---|
| `SceneRebuilder.gd` | **5.605** | **4.967** | 216,0 |
| `game/Enemy.gd` | 1.670 | 1.496 | 56,3 |
| `game/world/Transit.gd` | 1.643 | **1.507** | 65,0 |
| `game/life/vehicles/Bicycle.gd` | 1.632 | 1.459 | 64,9 |
| `game/world/Railway.gd` | 1.595 | 1.465 | 64,2 |
| `game/mountain/Cave.gd` | 1.588 | 1.439 | 59,3 |
| `game/world/WorldTown.gd` | 1.567 | 1.437 | 60,8 |
| `game/life/vehicles/Vehicles.gd` | 1.530 | 1.396 | 63,8 |
| `GameHUD.gd` | **923** | 843 | 37,6 |
| `VerifyGame.gd` | 849 | 783 | 40,4 |

### 1.3 Hệ thống đã có (đối chiếu 5 trụ cột)

| Trụ cột | Trạng thái | Bằng chứng |
|---|---|---|
| **1. Khám phá có thưởng** | ✅ Đủ | Thế giới 4×4 km stream, thành phố >5.000 toà, 5 đỉnh, 2 hang, biển FFT, 3 rương kho báu |
| **2. Giải đố thay cho cày** | 🟡 **4/13** | `PuzzleRules` 4 loại; 5 hòm; **thiếu 9 loại**; puzzle chỉ có 3 bậc độ khó (Thường/Tốt/Hiếm), thiếu Quý/Huyền thoại |
| **3. Chiêu thức mạnh, vui, không máu** | ✅ Đủ (thiếu vũ khí phụ) | `PlayerSkills` 21 chiêu, `Combat`, `SubdueRules`, công an Minsk, chữ tượng thanh; 7 vũ khí trong spec mới có 1 (Quạt Ba Tiêu) |
| **4. Sống cùng làng** | ✅ Đủ | `game/life/npc/` (lịch sinh hoạt, Affinity, Witness), trường 3A, chợ, sân bóng, bảng tin |
| **5. Không bao giờ hết game** | 🟡 **1/3** | `SeasonRules` + `DailyRules` chạy; **thiếu** album/nhật ký (B), căn cứ (C), lễ hội (F), chợ tem |

**Hệ thống lõi đã hoàn chỉnh:** GameService/State/Rules thuần (`game/core/` 35 file), save v4 có migration, kinh tế (loot/giá/trần ngày/bảo hiểm hòm), nhiệm vụ (**19 quest** trong 3 file JSON + quest sinh từ truyện), kể chuyện (3 truyền thuyết + StoryRunner + Dialogue + Cutscene + Storybook), bắn cung v2, súng sơn (navmesh + bot), nước thực, HUD, AutoQuality, Android export, xe đạp (1.459 dòng + pose + physics riêng).

### 1.4 Còn dở / còn thiếu — bảng gốc

| # | Hạng mục | Trạng thái thật | Bằng chứng | Phase |
|---|---|---|---|---|
| 1 | Album + nhật ký + tổng kết mùa | Chỉ có tab "Bộ sưu tập" trong Sổ tay (danh sách vật liệu) | `game/quest/JournalPanel.gd` **426 dòng**, 3 tab | **B** |
| 2 | Căn cứ bí mật 5 cấp | **0 dòng code** | grep `can_cu` = 0 | **C** |
| 3 | Xưởng chế đồ | **0 dòng code** | grep `craft` chỉ hit 1 UI shop | **C** |
| 4 | 9 mini-game còn lại | 4/13 | `PuzzleRules.KINDS` 4 khoá | **D** |
| 5 | Hòm Quý / Huyền thoại | Không có; `resolved_tier()` **âm thầm hạ** về bậc thấp nhất | `chests.json` max `hiem`; 5 hòm | **D** |
| 6 | Hang tầng 2–3 | Chỉ tầng 1: 7 phòng, 5 hòm, 4 bẫy, 1 trại | `cave_rooms.json` 2,6 KB | **D** |
| 7 | 2 bẫy còn thiếu (sàn sập, khí ngủ) | 4/6 loại | `TrapRules` chỉ `darts/boulder/net/bats` | **D** |
| 8 | Phương tiện: diều lượn, thuyền thúng, Cân đẩu vân, cổng dịch chuyển | **0 dòng code** | grep = 0; xe đạp đã có | **E** |
| 9 | Lễ hội cuối mùa | Cờ `festival` có, nội dung **0** | `SeasonRules:42`; grep `le_hoi` = 0 | **F** |
| 10 | Cửa hàng tem mùa | **0** | 3 nguồn tem, 0 chỗ tiêu | **F** |
| 11 | 7 vũ khí + 4 bí kíp trong spec | 1 vũ khí (Quạt Ba Tiêu), 2 bí kíp có trang | `pages.json` 2 mục | **R4** |
| 12 | Truyền thuyết chương 2–3 | 3/5 truyện (chương 1) | `assets/data/stories/` 3 file thật | **R4** |
| 13 | Chế độ chụp ảnh | **0** | grep `photo` chỉ hit tên prop | **R2** (Should — chuyển từ B 15/11/2026, §12.3 v2.12) |
| 14 | Mùa 2–6 (mưa bão, Trung thu, Tết, lúa chín, diều) | Chỉ có tên trong `seasons.json` | `rotation` 6 mục, 1 mùa có nội dung | **R4** |

### 1.5 Chẩn đoán "rời rạc" — 6 vòng lặp bị đứt

Đây là phần trả lời trực tiếp yêu cầu "không rời rạc, thiếu gameplay như hiện tại".

| # | Vòng lặp | Có nguồn? | Có chỗ tiêu / kết thúc? | Trạng thái | Phase đóng |
|---|---|---|---|---|---|
| L1 | **Vật liệu** (6 loại: tre, gỗ, dây thừng, sắt vụn, đá màu, ngọc hang) | ✅ hang, ven sông, phá bẫy | ❌ **0 lệnh chi** trong `game/core/actions/` | **Đứt** | C |
| L2 | **Tem mùa** | ✅ 3 truyền thuyết, lễ hội (chưa có) | ❌ **0 cửa hàng** | **Đứt** | F |
| L3 | **Bộ sưu tập** | ✅ câu cá, hái hoa, bắt côn trùng | ❌ không có nơi ghi nhận "gặp lần đầu" | **Đứt** | B |
| L4 | **Tiến trình mùa** | ✅ 35 ngày, thời tiết, chợ phiên | ❌ không có tổng kết, không có cao trào (lễ hội) | **Đứt** | B + F |
| L5 | **Độ hiếm 5 bậc** | ✅ `rarity.json`, loot, bảo hiểm hòm | ❌ hòm Quý/Huyền thoại không tồn tại; puzzle chỉ 3 bậc | **Đứt** | D |
| L6 | **Di chuyển** | ✅ đi bộ, xe đạp, chiêu Bay | ❌ không có leo/nước/bay đường dài; 4 phương tiện trong spec = 0 dòng | **Đứt** | E |

**Hệ quả người chơi cảm nhận được:** chơi 2 giờ thì mọi thứ đã thấy; không có lý do quay lại ngày mai ngoài 3 việc bảng tin; nhặt vật liệu xong không biết để làm gì.

### 1.6 Nợ kỹ thuật & rủi ro

| Mã | Rủi ro | Mức | Bằng chứng | Xử lý ở |
|---|---|---|---|---|
| **R1** | ~~Source không nằm trong git~~ | ✅ Đã xử lý | `81f76b6`, 1.384 file | — |
| **R2** | ~~`android/build/` 8,5 GB chưa gitignore~~ | ✅ Đã xử lý | `git ls-files android` = 0 | — |
| **R3** | `assets/` 2 GB không vào git → clone mới chưa chạy được | 🟠 Cao | chưa có repo asset, chưa có script tải | **W1.2** |
| **R4** | APK **1.735 MB**, pck mang cả cây asset | 🟠 Cao (mobile) | đo từ `artifacts/release/` | **W1.3** |
| **R5** | `SceneRebuilder.gd` 4.967 LOC gánh dựng cảnh + vòng lặp + camera + input + service + quick travel + ngày mới | 🟠 Cao | 216 KB | **W1.5** |
| **R6** | ~~Test runner trả exit code 1~~ | 🟢 Hạ mức | đo hôm nay: **exit 0**; v1.1 ghi 1 | W1.4 (vẫn parse stdout) |
| **R7** | ~~Không có CI~~ | ✅ **Đã xử lý** | `.github/workflows/ci.yml` có 5 job (`parse-all`, `data`, `tests`, `guards`, `docs`); đã merge `main` (`1d842ab`) và **CI chạy thật trên GitHub** — **28 lần** tới `330ce43`: 20 xanh, 8 đỏ (1 đỏ chủ đích `27ea332`; 5 đỏ 15/11 đóng ở `baff801`: flake `test_story_soi`, cổng README/min_tests lệch số giữa chuỗi W1.12, cổng P7 `Enemy.gd`; 1 đỏ cổng docs tại `7c8f239` đóng ở `f11479d`; 1 đỏ flake `test_story_soi` tại `550aa2f` — run `43691118529`, gốc flake sửa đóng ở `16e7881`; 3 run cuối đều xanh 5/5: `50b2d9b` — run [43696945323](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43696945323), `47e4789` — run [43697899730](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43697899730), `330ce43` — run [43699285921](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43699285921)) | **W1.4** (xong ở R1 bước 1–3, `82469ae`; merge `1d842ab`) |
| **R8** | `.superpowers/sdd/base/` 8 bản `SceneRebuilder.gd` cũ | 🟡 TB | 357 file / 6,2 MB | **W1.6** |
| **R9** | ~~`.git` 782 MB chưa `git gc`~~ | ✅ **Đã xử lý** | `git gc --aggressive` tại `538dff6`: 782 MB → **34,4 MB** | **W1.6** |
| **R10** | Tài liệu lệch (xem §1.7) | 🟡 TB | D3–D6 | **W1.7** |
| **R11** | `puzzles.json` chỉ 3 bậc, `resolved_tier()` hạ bậc âm thầm → hòm Quý ra đề Thường | 🟠 Cao (khi làm D) | `PuzzleRules.gd:22-35` | **W4.1** |
| **R12** | ~~`export_presets.cfg` Android đặt `texture_format/etc2_astc=false`~~ | ✅ **Báo động giả** | kiểm lại `export_presets.cfg`: `etc2_astc=false` chỉ nằm trong `[preset.0.options]` (**Windows**); `[preset.1.options]` (Android) không khai báo → engine mặc định `true`. Sửa theo cảnh báo cũ sẽ sửa preset Windows và APK **không đổi byte nào** | — (không sửa gì) |
| **R13** | `tools/ParseCheck.gd` chỉ quét `SceneRebuilder.gd` + `game/world/` → `core/`, `life/`, `ui/` không được parse-check | 🟠 Cao (khi bật CI) | đọc `ParseCheck.gd:6` — danh sách chỉ 2 mục; `DirAccess.get_files_at` không đệ quy | **W1.4** (`ParseCheckAll.gd`) |

### 1.7 Tài liệu lệch thực tế (doc drift)

| # | Tài liệu | Câu sai | Thực tế | Trạng thái |
|---|---|---|---|---|
| D1 | `CLAUDE.md` dòng 52 | "is not a git repo" | đã ghi đúng: git repo, `main`, remote | ✅ Đã sửa |
| D2 | plan files | "không commit" | đã bỏ quy ước chặn commit | ✅ Đã sửa |
| D3 | `README.md` dòng 11 + 116 | "954 bài kiểm thử" | **1.114** | ❌ Còn |
| D4 | `README.md` ~dòng 108 | "Chất lượng đồ hoạ đổi trong menu Cài đặt" | từ 2026-10-16 `AutoQuality` tự chỉnh, không còn menu | ❌ Còn |
| D5 | `2026-09-30-plan6-story.md` | **0/16** checkbox | nội dung đã ship (3 truyện + runner) | ❌ Còn (v1.1 ghi 0/15 — đếm lại là 16) |
| D6 | `README.md` phần build | không nói APK 1,7 GB / cần GitLab asset | người mới clone sẽ không chạy được | ❌ Còn (thêm ở W1.7) |
| D7 | `docs/TECH-DESIGN.md` (**848 dòng**, 15:20) | viết theo **PRD v1.0**, phạm vi chỉ "A phần còn lại + B" | `docs/TECH-PLAN.md` (**730 dòng**) mới là bản full-scope; TECH-DESIGN đã lỗi thời | ❌ Còn — cần đánh dấu superseded ở W1.7, tránh 2 nguồn sự thật |
| D8 | Chính PRD này (v2.0–v2.1) + `TECH-PLAN.md` | ghi "tổng 136.204 dòng", `SceneRebuilder` 4.967, `Transit` 1.507 | đó là **dòng không rỗng**; dòng vật lý là **153.484 / 5.605 / 1.643** | ✅ Đã sửa ở v2.2 (§1.2) |
| D9 | PRD v2.0 §12.1 + `TECH-PLAN.md` | `UI-ALBUM.md` = 723 dòng | **910 dòng**, 65,2 KB | ✅ Đã sửa ở v2.2 (§12.1) |
| D10 | PRD v2.0–v2.1 | `JournalPanel.gd` = 371 dòng; `GameHUD.gd` = 843 | **426** dòng; **923** dòng (843 là LOC) | ✅ Đã sửa ở v2.2 (§1.4, §1.2) |

### 1.8 Đối chiếu `TECH-PLAN.md` — 3 đính chính đã áp vào PRD

Architect phản biện bản v2.0 ngày 14/11; tôi kiểm lại từng điểm bằng file thật rồi sửa:

| # | PRD v2.0 nói | Kiểm lại | Đã sửa |
|---|---|---|---|
| C1 | R12: Android preset đặt `etc2_astc=false` | **Sai.** `export_presets.cfg`: `etc2_astc=false` chỉ nằm trong `[preset.0.options]` (Windows); `[preset.1.options]` (Android) không khai báo → mặc định `true` | R12 → báo động giả; W1.3 không còn việc "sửa etc2_astc" |
| C2 | AC-04.1: không file `.gd` > 1.500 dòng | **Đã fail sẵn.** `game/world/Transit.gd` = **1.507** dòng | AC-04.1 + S3 ghi rõ ngoại lệ, phải hạ trong W1.5 |
| C3 | AC-03.2: CI đỏ khi `ParseCheck` báo lỗi | **Đúng trên giấy.** `ParseCheck.gd:6` chỉ quét `SceneRebuilder.gd` + `game/world/` (không đệ quy); `core/`, `life/`, `ui/` chưa từng được parse | AC-03.2 + AC-04.2 + W1.4 → `ParseCheckAll.gd` quét đệ quy `game/` + `ui/` + script gốc; **cố ý bỏ** `tests/`, `tools/`, `.superpowers/`, `.godot/`, `artifacts/` (xem v2.4); thêm **R13** |
| C4 | Q2: "kiểm hạn mức tier GitLab rồi chọn LFS/bundle" | Instance là `git.thuongh.xyz` (CE self-hosted, API 19.5.3), `glab` đã đăng nhập | W1.2 + AC-02.7 chốt **bundle + manifest, không LFS**; không cần token mới |

### 1.9 Đối chiếu `UI-UX.md` + `UI-ALBUM.md` — 4 điểm đã áp vào PRD

@UI-Designer bàn giao 14/11; tôi kiểm lại từng điểm bằng file thật:

| # | UI nêu | Kiểm lại | Đã áp vào PRD |
|---|---|---|---|
| U1 | AC-06.2 ("đúng 5 tab") mâu thuẫn AC-10.2 ("tab Ảnh của tôi") | **Đúng.** `UI-ALBUM.md` §0 chốt **6 tab dọc**: 5 nhóm sưu tầm + **Nhật ký**; "Tổng kết mùa" là **nút ở chân rail**, không phải tab | AC-06.2 → 6 tab; AC-10.2 → ảnh là **khối đầu tab Nhật ký**, tối đa 12 |
| U2 | Nút chạm quá nhỏ trên điện thoại (21/29/30 dp) | **Đúng.** Rail 42 px: `game/ui/MapPanel.gd:36` `const RAIL_BTN := 42.0`; hotbar 58, nút hành động 60 (`game/HudRadialLayout.gd:9` `const BUTTON := 60.0`). Với `stretch canvas_items` + `aspect keep`, máy 20:9 (800×360 dp) cho scale **0,5** → 21/29/30 dp, dưới ngưỡng 44 dp. Đổi `aspect = expand` không cứu (vẫn khớp chiều cao) | Thêm **W1.8** + **US-03B**, ngưỡng **88 px logic (= 44 dp)**; chỉ sửa **4 file HUD** (`GameHUD.gd`, `game/CombatHUD.gd`, `game/ui/MapPanel.gd`, `game/HudRadialLayout.gd`), không đổi `project.godot` |
| U3 | Thiếu nút **Nhảy** và nút **E** trên chạm | **Đúng.** `GameHUD.gd:408` `action_cluster.visible = false`; không có nút `E` (mở hòm / nói chuyện / lên xe). Hotbar 15 ô hiện trên touch: `GameHUD.gd:893` `hotbar.visible = is_touch_needed()` — nhưng 15 ô đó **chính là** vòng chiêu | AC-03B.2 → có nút Nhảy + nút E, chỉ hiện ở touch; AC-03B.3 → touch hiện **đủ 15 đĩa chiêu quanh orb** (2 vòng cung, bản `7fb15be`), cả 15 chiêu bấm được, bàn phím ẩn cả vòng (**hoàn tác phương án A 15/11/2026 theo yêu cầu Thuong**) |
| U4 | Số đo tài liệu lệch: `UI-ALBUM.md` 910 dòng, `JournalPanel.gd` 426, `GameHUD.gd` 923 | **Đúng cả ba** (đo lại: 910 / 426 / 923) | §1.2, §1.4, §12.1 đã sửa; ghi thành D8–D10 ở §1.7 |

**Ghi nhận thêm (không phải lỗi của UI):** `UI-ALBUM.md` §1.4 nêu đúng — `ui/` **không phải** thư mục script; các panel thật nằm ở `game/quest/JournalPanel.gd` và `game/ui/MapPanel.gd`. PRD từ v2.2 dùng đường dẫn thật.

---

## 2. Vấn đề, người dùng, tiêu chí thành công

### 2.1 Vấn đề

**V1 — với người chơi: nội dung rời rạc.** 153k dòng code (136k LOC) và 19 nhiệm vụ, nhưng 6 vòng lặp ở §1.5 đều đứt. Người chơi không có mục tiêu dài hạn, không có nơi tiêu vật liệu, không có lý do quay lại sau khi xem hết. Đây là lý do "thiếu gameplay" dù số tính năng nhiều.

**V2 — với đội làm game: nền chưa đủ an toàn để làm nội dung lớn.** Source đã vào git (rủi ro mất trắng hết), nhưng không CI, một file 4.967 LOC, và asset 2 GB chưa có đường phân phối. Làm C/D/E trên nền này là nhân rủi ro hồi quy lên 6 tuần nội dung.

**V3 — với người chơi mobile: sản phẩm chưa giao được.** APK 1.735 MB vượt xa ngưỡng tải thoải mái của cửa hàng ứng dụng và vượt dung lượng thiết bị phổ thông.

### 2.2 Persona

| Persona | Mô tả | Nhu cầu chính | Phase phục vụ |
|---|---|---|---|
| **P1 — Người chơi hoài niệm** | 25–45 tuổi, 30–60 phút/buổi tối | Thấy tiến bộ, có chuyện để kể lại | B, C, F |
| **P2 — Người chơi nhỏ tuổi** | 8–12 tuổi, PC + Android | Bộ sưu tập dễ hiểu, phần thưởng nhìn thấy | B, D |
| **P3 — Người chơi mobile** | điện thoại tầm trung, tải qua store | Tải nhanh, không nóng máy, điều khiển chạm | A (W1.3), D (UI chạm) |
| **P4 — Dev/agent** (nội bộ) | làm tính năng theo plan | Build xanh, file vừa, tài liệu đúng | A |

### 2.3 Tiêu chí thành công

| # | Tiêu chí | Cách đo | Cổng |
|---|---|---|---|
| S1 | Clone mới dựng lại được | clone GitHub + tải asset GitLab + `--headless --import` + test → `TESTS PASSED: 1114 run, 0 failed` | R1 |
| S2 | Mọi push lên `main` và mọi PR được kiểm tra | PR cố tình hỏng 1 assert → CI đỏ < 10 phút; revert → xanh | R1 |
| S3 | Không file nào quá lớn | `SceneRebuilder.gd` **≤ 3.000 dòng vật lý** cuối R1, **≤ 1.500 LOC** cuối R2 (sau S6/S7); file mới ≤ 800 LOC; mọi file `.gd` khác trong `game/` ≤ 1.500 **LOC** (dòng không rỗng; ngoại lệ duy nhất: `Transit.gd` phải xuống ≤ 1.500 trong W1.5) | R1 + R2 |
| S4 | Giao được trên mobile | APK ≤ **1,0 GB** (từ 1.735 MB), ảnh A/B không khác biệt ở khoảng cách chơi | R1 |
| S5 | Người chơi thấy tiến bộ | Album mở được, đúng số mục; nhật ký có ≥ 1 dòng sau 1 ngày chơi | R1 |
| S6 | Vật liệu có chỗ tiêu | chơi 1 giờ nhặt được ≥ 5 vật liệu và tiêu được trong căn cứ/xưởng | R2 |
| S7 | Trụ cột giải đố đóng | 13/13 mini-game chơi được; hòm Quý ra đề Quý (không hạ bậc) | R2 |
| S8 | Một mùa chơi trọn vẹn | từ ngày 1 đến 35: có lễ hội, tiêu được tem, có trang tổng kết + danh hiệu | R3 |
| S9 | Không hồi quy | 1.220 test vẫn xanh + golden path 12 mục không mục nào fail | mỗi release |

---

## 3. "Đầy đủ" nghĩa là gì — đối chiếu 5 trụ cột

Yêu cầu của người dùng là "đầy đủ, ready for production, không rời rạc". Tài liệu này định nghĩa "đầy đủ" thành **3 mức**, để không có chỗ mơ hồ:

| Mức | Định nghĩa | Gồm | Thời lượng | Cam kết? |
|---|---|---|---|---|
| **Đủ trụ cột** | 5 trụ cột trong `gameplay-design.md` §1 đóng đủ, 6 vòng lặp ở §1.5 không còn đứt, Mùa 1 chơi trọn vẹn | R1 + R2 + R3 | **23 tuần** | ✅ **Cam kết** |
| **Đủ spec** | Thêm mọi thứ `gameplay-design.md` liệt kê: 7 vũ khí, 4 bí kíp, 5 truyện, 13 mini-game (đã có ở mức trên), mùa 2–6 | R4 | +16–20 tuần [ước lượng] | ❌ Backlog |
| **Live service** | Mùa mới vô hạn, online, tài khoản, trao đổi | ngoài spec hiện tại | không ước lượng | ❌ Không làm |

### 3.1 Bảng đóng trụ cột

| Trụ cột | Thiếu gì | Phase đóng | AC nghiệm thu |
|---|---|---|---|
| 1. Khám phá có thưởng | Không thiếu; nhưng thưởng khám phá chưa được ghi nhận | B | US-06, US-07 |
| 2. Giải đố thay cho cày | 9/13 mini-game; 2/5 bậc độ khó; 2 tầng hang; 2 bẫy | D | US-17 → US-21 |
| 3. Chiêu thức mạnh, vui, không máu | Đủ cho trụ cột; vũ khí phụ là backlog | (R4) | — |
| 4. Sống cùng làng | Đủ; bạn bè chưa có chỗ chơi chung | C | US-15 |
| 5. Không bao giờ hết game | Album/nhật ký, căn cứ, lễ hội, chợ tem, tổng kết mùa | B, C, F | US-06 → US-10, US-11, US-27 → US-29 |

### 3.2 Khoảng trống ngoài A–E (đưa vào roadmap, không bỏ sót)

| Khoảng trống | Nơi xử lý | Ghi chú |
|---|---|---|
| 9 mini-game còn thiếu | **R2 / D** | 8 cơ chế mới + 1 tổ hợp (Hòm Huyền thoại) |
| Lễ hội cuối mùa (ngày 29–35) | **R3 / F** | cờ đã có, chỉ thiếu nội dung |
| Chợ tem mùa | **R3 / F** | chỗ tiêu cho tem |
| Tổng kết mùa + danh hiệu | **R1/B** (trang) + **R3/F** (danh hiệu, chốt mùa) | |
| 7 vũ khí + 4 bí kíp còn thiếu | **R4** | không chặn trụ cột nào |
| Truyền thuyết chương 2–3 (Cây đa, Hang sau thác) | **R4** | phụ thuộc chương 1 đã xong |
| Mùa 2–6 | **R4** | cần nội dung mới, không phải code |
| Chế độ chụp ảnh | **R2** (Should) | chuyển từ R1/B 15/11/2026 (§12.3 v2.12); spec §9 có liệt kê |
| Online / tài khoản / NetService | **Không làm** | spec đã hoãn |

---

## 4. Lộ trình: 6 phase, 3 release

### 4.1 Bảng phase

| Phase | Tên | Mục tiêu | Đầu ra kiểm chứng được | Phụ thuộc | Ước lượng | Cổng ra (exit criteria) |
|---|---|---|---|---|---|---|
| **A** | Đóng gói & Ổn định | Clone mới chạy được; CI bắt hồi quy; asset mobile gọn; `SceneRebuilder.gd` (5.605 dòng vật lý) được tách | `fetch_assets` + CI xanh + APK ≤ 1,0 GB + `SceneRebuilder` ≤ 3.000 dòng vật lý cuối R1 | — | **3 tuần** | S1, S2, S3, S4 |
| **B** | Album & Nhật ký | Người chơi thấy tiến bộ; "gặp lần đầu" được ghi | Album 6 tab + save v5 | A | **3 tuần** | S5, S9 |
| **C** | Căn cứ bí mật | Vật liệu có chỗ tiêu; mục tiêu dài hạn | Căn cứ 5 cấp + xưởng chế + tủ trưng bày + save v6 | B | **4 tuần** | S6, S9 |
| **D** | Hang tầng 2–3 + 9 mini-game | Trụ cột giải đố đóng đủ; hòm Quý/Huyền thoại có thật | 13/13 mini-game, 5 bậc đề, 3 tầng hang, 6/6 bẫy | C | **6 tuần** | S7, S9 |
| **E** | Phương tiện & di chuyển | Cảm giác tự do, mở chiều dọc | 4 phương tiện + 5 cổng, mỗi thứ có chuỗi mở khoá | D | **4 tuần** | S9 + AC-E |
| **F** | Lễ hội & Tổng kết mùa | Mùa có cao trào; tem có chỗ tiêu | Tuần lễ hội + chợ tem + tổng kết + danh hiệu | C, E | **3 tuần** | S8, S9 |

### 4.2 Ba release

| Release | Phase | Tuần | Bản chơi được cuối release | Người duyệt thấy gì |
|---|---|---|---|---|
| **R1** | A + B | 0–6 | Nền an toàn + bộ sưu tập | Clone mới chạy, CI xanh, APK nhẹ hơn, Album mở được |
| **R2** | C + D | 6–16 | Kinh tế khép kín + hang 3 tầng | Nhặt vật liệu → xây căn cứ → chế đồ → mở hòm Quý |
| **R3** | E + F | 16–23 | Mùa hè trọn vẹn | Bay lượn, đi thuyền, lễ hội, tổng kết mùa có danh hiệu |

> Mỗi release phải **chơi được từ đầu đến cuối** bằng save mới và bằng save cũ đã migrate. Không release nào được để tính năng dở dang.

### 4.3 Cơ sở ước lượng (để kiểm tra lại, không phải số bịa)

| Việc | Cơ sở đo được | Suy ra |
|---|---|---|
| 1 mini-game mới | 4 loại đã có: Rules 35–212 dòng + Scene 177–276 dòng + test | 9 loại ≈ **3.500–4.500 dòng** |
| 1 phương tiện | Xe đạp: `Bicycle.gd` 1.459 + `BikePose` + `VehicleRules` ≈ 1.900 dòng | 4 phương tiện ≈ **4.000–5.000 dòng** (cổng dịch chuyển rẻ hơn) |
| 1 tầng hang | Tầng 1: `SecretCave` 700 + `CaveChests` 819 + `Traps` 529 + `Camp` 180 + data 2,6 KB ≈ 2.400 dòng | 2 tầng ≈ **2.500–3.000 dòng** (tái dùng khung) |
| Album | Không có mẫu tương đương; `JournalPanel` **426 dòng** là mẫu gần nhất | ≈ **1.500 dòng** + data (khớp `UI-ALBUM.md`: 910 dòng spec) |
| Căn cứ + xưởng chế | Không có mẫu; gồm Rules + UI + data + cân bằng | ≈ **3.000–3.500 dòng** |
| Năng suất giả định | 120–200 dòng/ngày cho hệ thống mới có test + chơi thử | dùng để quy đổi ra tuần |

**Vì sao v1.1 ước A+B = 3 tuần mà bản này 6 tuần:** v1.1 chỉ tính CI + tách file + Album. Bản này thêm **repo asset GitLab + pipeline tối ưu mobile (APK 1.735 MB → ≤ 1,0 GB) + cổng QC chạy game thật**. Ba việc đó chưa từng nằm trong ước lượng cũ. Đây là ước lượng trung thực hơn, không phải phình phạm vi.

### 4.4 Vì sao thứ tự A → B → C → D → E → F

- **A trước tiên:** không có CI và không tách file thì 6 tuần nội dung của D sẽ tạo hồi quy âm thầm.
- **B trước C:** tủ trưng bày của căn cứ chính là Album nhìn từ trong game; làm B trước thì C không phải viết lại.
- **C trước D:** D tạo ra rất nhiều vật liệu mới (hòm Quý, huyền thoại); nếu chưa có chỗ tiêu thì D lại đẻ thêm tiền chết.
- **D trước E:** lông khỉ vàng (mở Cân đẩu vân) nằm trong hang; cổng dịch chuyển cần đá khắc ở tầng 3.
- **E trước F:** lễ hội có thi thả diều và đua thuyền — cần E xong mới có hoạt động thật.
- **F cuối:** chốt mùa, cần C (căn cứ để trưng bày danh hiệu) và E (hoạt động thi đấu).

---

## 5. Phạm vi IN / OUT

### 5.1 Phase A — Đóng gói & Ổn định

| Mã | Việc | Ghi chú |
|---|---|---|
| W1.1 | ✅ **Baseline git — XONG 14/11/2026** | `81f76b6`, 1.384 file, 35,1 MB |
| W1.2 | **Repo asset trên GitLab** (`git.thuongh.xyz`, CE self-hosted — `glab` đã đăng nhập, không cần token mới) + `tools/fetch_assets.ps1` tải theo tag, kiểm SHA-256 | Architect chốt: **bundle + manifest + `SHA256SUMS`, KHÔNG dùng LFS** (2 GB blob chỉ đọc; LFS bắt mọi clone kéo đủ 2 GB). Asset gốc vẫn giữ trên máy dev vì instance không geo/HA |
| W1.3 | **Tối ưu asset cho mobile, không giảm chất lượng nhìn thấy** | ASTC/ETC2, LOD cho `.glb`, re-encode `.jpg`/`.png` theo texel density, bitrate audio; mục tiêu APK ≤ 1,0 GB |
| W1.4 | **CI** (GitHub Actions): `ParseCheckAll.gd` (quét đệ quy toàn `game/`+`tools/`+`tests/`+`SceneRebuilder.gd`) + `run_tests.gd`, đọc stdout; chặn file > 100 MB và `assets/` lọt vào | Không đưa `VerifyGame` vào CI (cần GPU, 25 phút) |
| W1.5 | **Tách `SceneRebuilder.gd`** (**5.605 dòng vật lý / 4.967 LOC**) theo ranh giới có sẵn: camera / quick travel / service wiring / new-day / dựng cảnh — vòng **S1–S5**; mục tiêu cuối R1 là **≤ 3.000 dòng vật lý** (vòng S6/S7 đưa xuống ≤ 1.500 LOC ở R2); **kèm hạ `Transit.gd` 1.507 → ≤ 1.500 LOC** | Chỉ di chuyển code, 1 commit/bước, test xanh mỗi bước |
| W1.6 | **Dọn rác:** ✅ `git gc` xong tại `538dff6` (782 MB → 34,4 MB); còn: xoá `.superpowers/sdd/base` (357 file), xoá probe tạm | |
| W1.7 | **Sửa doc drift D3–D6** | README 954 → 1.114; bỏ menu chất lượng; tick plan6 (0/16); thêm mục "tải asset" vào README |
| W1.8 | **Sửa HUD chạm** (`GameHUD.gd`, `game/CombatHUD.gd`, `game/ui/MapPanel.gd`, `game/ui/HudRadialLayout.gd`): nút ≥ 88 px logic, thêm nút Nhảy + nút E, vòng chiêu touch = **đủ 15 đĩa 90 px quanh orb** (2 vòng cung; bàn phím ẩn cả vòng), đẩy thanh đáy/joystick ra khỏi vùng gesture — **[ước lượng] ~2–3 ngày** | Lỗi parity, không phải tính năng mới; `project.godot` không đổi. Chi tiết `UI-UX.md` §5.3 |

### 5.2 Phase B — Album & Nhật ký

| Mã | Việc | Ghi chú |
|---|---|---|
| W2.1 | `assets/data/album.json`: 5 nhóm (cá, hoa/cây, côn trùng, vật phẩm hang, tem), mỗi mục có `id`, `name`, `kind`, `hint_place`, `tier` | Nội dung là dữ liệu |
| W2.2 | `game/core/AlbumRules.gd` thuần: `entry_for`, `seen`, `completion` | Test headless |
| W2.3 | Handler `album_see` trong `game/core/actions/` | Đúng `CONTRACTS.md` |
| W2.4 | `AlbumPanel.gd`: **6 tab** (5 nhóm + Nhật ký), ô đã gặp có ảnh + tên, ô chưa gặp mờ + gợi ý vùng | Mở từ Sổ tay; spec chi tiết `UI-ALBUM.md` |
| W2.5 | Nhật ký: mỗi `new_day` ghi tối đa 1 dòng từ sự kiện hôm trước | Tránh spam |
| W2.6 | Trang tổng kết mùa (khung): số nhiệm vụ, xu, mục album mới | F sẽ thêm danh hiệu |
| W2.7 | Save **v5** + migration v4 → v5 (`profile/album`, `profile/diary`) | |
| W2.8 | Hook "gặp lần đầu" vào 5 nguồn: câu cá, hái hoa, bắt côn trùng, mở hòm hang, nhận tem | Mỗi hook 1 dòng gọi service |
| W2.9 | **Chế độ chụp ảnh** (Should): chụp khung hình, lưu tối đa 12 ảnh vào album | **Đã chuyển sang R2** (15/11/2026) — dùng đúng quyền cắt ghi sẵn ở hàng này; R1 còn 2 hạng mục Must đang chạy (W1.3, W1.5). Xem §12.3 v2.12 |

### 5.3 Phase C — Căn cứ bí mật

| Mã | Việc | Ghi chú |
|---|---|---|
| W3.1 | `assets/data/base.json`: 5 cấp, giá **200 / 600 / 1.500 / 3.500 / 8.000 xu** + vật liệu theo cấp | Giá lấy từ spec §4, không tự đặt |
| W3.2 | `game/core/BaseRules.gd` thuần: `cost(level)`, `can_upgrade`, `unlocks(level)` | Test headless |
| W3.3 | Handler `base_upgrade` + `base_craft` trong `game/core/actions/` | Vật liệu tiêu ở đây |
| W3.4 | `game/life/base/TreeHouse.gd`: chòi trên cây gần sân bóng, hình khối theo cấp | 5 cấp khác nhau nhìn thấy được |
| W3.5 | `BasePanel.gd`: nâng cấp, xưởng chế, tủ trưng bày | Tái dùng `Glass.gd`, `RpgMenuFrame` |
| W3.6 | Xưởng chế: công thức trong `assets/data/crafts.json` (trang trí, dụng cụ, đồ ăn) | Không chế vũ khí mạnh (giữ cân bằng) |
| W3.7 | Giường nghỉ (hồi thể lực + lưu) + bản đồ kho báu (3 điểm chưa mở) | |
| W3.8 | Bạn bè ghé chơi: 1 trong 3 bạn theo lịch, thoại, +Affinity có trần ngày | Dùng `Friends.gd`, `Affinity` |
| W3.9 | Save **v6** + migration v5 → v6 (`profile/base`, `profile/crafts`) | |

### 5.4 Phase D — Hang tầng 2–3 + 9 mini-game

| Mã | Việc | Ghi chú |
|---|---|---|
| W4.1 | Mở rộng `puzzles.json` lên **5 bậc** cho 4 loại cũ; sửa `resolved_tier()` để **không âm thầm hạ bậc** (trả lỗi rõ) | R11 |
| W4.2 | 4 mini-game đợt 1: ghép tranh trượt, mê cung bi, cân đĩa đá, câu đố dân gian/ghép chữ | Rules + Scene + test |
| W4.3 | 4 mini-game đợt 2: gương dẫn tia sáng (3D), Tháp Hà Nội, ô ăn quan, Sokoban đẩy tượng | |
| W4.4 | **Hòm Huyền thoại**: chuỗi 3 mini-game giới hạn giờ | Tổ hợp, không cơ chế mới |
| W4.5 | Hang **tầng 2**: 8–10 phòng, 1 trại, 3–5 nhánh, lối tắt 1 chiều, 1 tường giả, 5 hòm (tới Quý) | `cave_rooms_2.json` |
| W4.6 | Hang **tầng 3**: như trên + hòm Huyền thoại + đá khắc (mở cổng dịch chuyển) | `cave_rooms_3.json` |
| W4.7 | 2 bẫy mới: **sàn sập** (rơi xuống tầng dưới), **khí ngủ** (mờ màn, đi chậm) | `TrapRules` + `Traps.gd` |
| W4.8 | Bọn săn kho báu lậu trong hang: tranh hòm, vô hiệu hoá → công an áp giải → thưởng | Dùng `SubdueRules` |

### 5.5 Phase E — Phương tiện & di chuyển

| Mã | Việc | Ghi chú |
|---|---|---|
| W5.1 | **Xe đạp địa hình**: nâng cấp từ xe hiện có, mở bằng chuỗi thắng đua đèo | Khác biệt: leo dốc, tốc độ, độ bền |
| W5.2 | **Diều lượn**: thả từ đỉnh, lượn theo gió, hạ cánh an toàn | Chuỗi cắm cờ đỉnh |
| W5.3 | **Thuyền thúng**: sông + biển gần bờ, không lên bờ, lật thì về bờ | Chuỗi dọn sông |
| W5.4 | **Cân đẩu vân**: thay chiêu Bay hiện có, mây ngũ sắc; ai đã có Bay được tặng | Chuỗi 3 lông khỉ vàng |
| W5.5 | **5 cổng đá cổ**: làng, thác, đỉnh núi, thành phố, biển; mỗi cổng 1 câu đố nhỏ; dịch chuyển tốn nội lực | Cần đá khắc ở D |
| W5.6 | Chuỗi nhiệm vụ mở khoá cho từng phương tiện | Dữ liệu JSON, không hardcode |

### 5.6 Phase F — Lễ hội & Tổng kết mùa

| Mã | Việc | Ghi chú |
|---|---|---|
| W6.1 | **Tuần lễ hội ngày 29–35**: 4 hoạt động thi (đua thuyền/xe đạp, bóng đá, thả diều, bắn ná) | Dùng lại `Races`, `FootballField`, `Archery` |
| W6.2 | Chợ đêm + pháo hoa đêm | Trang trí + VFX |
| W6.3 | Điểm thi → tem mùa; bảng điểm theo ngày | Có trần ngày |
| W6.4 | **Cửa hàng tem mùa**: trang phục, trang trí, danh hiệu; hết mùa tem mất | Chỗ tiêu cho L2 |
| W6.5 | **Trang tổng kết mùa** hoàn chỉnh + danh hiệu; giữ tiến trình theo spec §3 | Mở rộng W2.6 |
| W6.6 | Chuyển mùa: quay vòng theo `seasons.json`, giữ cấp/căn cứ/album/phương tiện/quan hệ | Không xoá tiến trình |

### 5.7 OUT — không làm trong R1–R3

- ❌ 7 vũ khí + 4 bí kíp còn thiếu (R4)
- ❌ Truyền thuyết chương 2–3 (R4)
- ❌ Mùa 2–6 nội dung (R4)
- ❌ Chơi mạng / tài khoản / NetService
- ❌ Thay đổi cân bằng kinh tế đã phát hành (giá, loot, trần ngày) — chỉ **thêm** chỗ tiêu mới
- ❌ Đổi pipeline bake thế giới (`gen_world.py`, `gen_transit.py`) — tránh rebake 8 + 20 phút
- ❌ Đụng `artifacts/`, `video/`; `assets/` chỉ đọc để tối ưu, không sửa nội dung nghệ thuật
- ❌ Viết lại `GameHUD.gd` (chỉ **sửa kích thước/nút cho touch** theo W1.8, và thêm nút mở Album/Căn cứ — không tái cấu trúc)
- ❌ Setting "Giảm chuyển động" (R1) — animation hiện đều ≤ 250 ms; thêm khi có phản hồi thật từ người chơi
- ❌ Bất kỳ thay đổi nào làm đỏ 1 trong 1.220 test hiện có

---

## 6. User stories & Acceptance Criteria

### Phase A — Đóng gói & Ổn định

#### US-01 — Baseline git (P4, Must) — ✅ ĐÃ ĐẠT 14/11/2026
*Là dev, tôi muốn toàn bộ source trong git để sự cố máy không xoá mất 136k dòng.*

**AC-01.1** ✅ `[M]` `git ls-files` = **1.429** file (đo tại `82469ae`; baseline `81f76b6`: 1.384); có `project.godot`, `SceneRebuilder.gd`, `game/`, `tests/run_tests.gd`, `shaders/`.
**AC-01.2** ✅ `[M]` `git status --porcelain` không còn file source nào chưa track; chỉ còn tài liệu đang soạn (`docs/PRD.md`, `docs/TECH-PLAN.md`, `docs/UI-*.md`).
**AC-01.3** ✅ `[M]` `git ls-files android` = 0; `git ls-files .superpowers` = 0.
**AC-01.4** ✅ `[M]` file tracked lớn nhất 20,4 MB ≤ 100 MB; tổng **36,8 MB** (đo tại `82469ae`; baseline `81f76b6`: 35,1 MB).
**AC-01.5** ⏳ `[G]` phụ thuộc W1.2: clone GitHub + tải asset GitLab → `--headless --import` → `TESTS PASSED: 1220 run, 0 failed`. Trên clone **không** có `assets/`: **1079 run + 141 skipped = 1.220**, 0 failed — cũng là xanh hợp lệ (141 test của 17 suite trong `tests/needs_assets.txt` bị skip, không phải mất test). (v2.11: 973/1.114 → 1.213 theo `min_tests.txt` sau W1.11–15 + 2 test UI cuối ngày + 20 test adversarial port từ QA ở `550aa2f` + 2 test khóa grep guard ở `b6ee501`; v2.13: + 7 test `adv_guards` port ở `88a7621` → 1.220)

#### US-02 — Asset trên GitLab, gọn cho mobile (P3, P4, Must)
*Là người chơi mobile, tôi muốn tải game về nhanh và không tốn 1,7 GB dung lượng.*

**AC-02.1** `[M]` Repo asset trên GitLab tồn tại, có tag `assets-v1`; `tools/fetch_assets.ps1` tải + giải nén + in `checksum OK`; chạy lại lần 2 không tải lại.
**AC-02.2** `[M]` Tổng dung lượng asset sau tối ưu ≤ **1,0 GB** (từ 2.042,7 MB), có bảng so sánh từng nhóm trong `docs/ASSET-OPT.md`.
**AC-02.3** `[M]` Bản cài đặt lại ≤ **1,0 GB** (từ 1.735 MB) — ngưỡng tính trên **dung lượng tải về**: AAB cho store, APK cho QC. Trước khi đo phải sửa cấu hình đang lệch (`export_format="aab"` nhưng `export_path` là `.apk`).
**AC-02.4** `[G]` Ảnh A/B ở 3 cảnh đại diện (làng lúc 7:00, hang tầng 1, biển lúc 17:00) ở khoảng cách chơi 1–30 m: không thấy khác biệt khi xem cạnh nhau ở 100%; ảnh lưu `artifacts/asset-ab/`.
**AC-02.5** `[M]` Không texture nào bị giảm độ phân giải hiển thị dưới ngưỡng texel density đã chốt; danh sách ngoại lệ có lý do ghi trong `ASSET-OPT.md`.
**AC-02.6** `[G]` Trên thiết bị Android tham chiếu, FPS trung bình 60 giây không giảm quá 5% so với bản trước tối ưu; `AutoQuality` giữ cùng mức.
**AC-02.7** `[M]` Cách chọn LFS/bundle có lý do ghi trong `docs/ASSET-OPT.md` — **đã chốt: bundle + manifest, không LFS** (xem `TECH-PLAN.md` §asset); hạn mức tier ghi kèm.

#### US-03 — CI bắt hồi quy (P4, Must)
*Là dev, tôi muốn mỗi push lên `main` và mỗi PR được kiểm tra tự động.*

**AC-03.1** `[M]` Workflow chạy **khi push lên `main`** và **mọi pull request** (`.github/workflows/ci.yml:7–10`); push lên nhánh khác mà **không** mở PR thì **không** chạy. 5 job song song (`parse-all`, `data`, `tests`, `guards`, `docs`), timeout 5–12 phút/job; đo 14/11 trên máy dev: parse 7,2 s, tests 37 s.
**AC-03.2** `[M]` Job `parse-all` **đỏ** khi log có dòng `PARSE FAIL: <path>[:<line>] <msg>`, có `SCRIPT ERROR`, **thiếu** dòng tổng kết `PARSE CHECK ALL: <n> files scanned, failures: <m>`, hoặc `n < 276`. Phạm vi quét thật của **`ParseCheckAll.gd`**: **`game/` + `ui/` (đệ quy) + `*.gd` ở gốc** (`SceneRebuilder.gd`, `GameHUD.gd`); **cố ý bỏ** `tests/` (script test-only — job `tests` đã bắt), `tools/` (tooling: tool hỏng không được làm đỏ cổng parse của game), `.superpowers/`, `.godot/`, `artifacts/`. Không dùng `ParseCheck.gd` (chỉ 2 mục, không đệ quy).
**AC-03.3** `[M]` Job `tests` **đỏ** khi log có dòng `FAIL `, có `TESTS FAILED`, **thiếu** dòng `TESTS PASSED: <n> run, <m> failed[, <k> skipped]`, `m ≠ 0`, hoặc **`n + k ≠ min_tests.txt`** (`.github/ci/min_tests.txt`, đang **1.220** — cổng đọc số từ file, không hardcode). Tiêu chí là **run + skipped**, không phải `run` đơn thuần: checkout **không** `assets/` cho **1079 run + 141 skipped** và vẫn **xanh**; chỉ khi một suite biến mất mới đỏ. (v2.11: 1.114 → 1.213; v2.13: → 1.220 sau khi port 7 test `adv_guards` ở `88a7621`)
**AC-03.4** `[M]` Cả 5 job **xanh** khi chạy trên **clone sạch của commit `82469ae`** (nhánh `chore/r1-ci` đã xoá sau merge) ở **hai** điều kiện: không `assets/` (**973 run + 141 skipped = 1.114**, 0 failed) và có `assets/` (**1.114 run, 0 failed**). Không đòi "xanh trên `81f76b6`": commit đó có trước hạ tầng CI, và trên clone không asset thì 141 test luôn skip. Verdict đọc **stdout**, **không** đọc exit code của Godot (pass vẫn có thể exit 1 do leak RID lúc thoát).
**AC-03.5** `[M]` Commit cố tình sửa sai 1 assert → đỏ; revert → xanh (2 lần chạy thật). *Đã kiểm 14/11/2026 trên `main` @ `04ef371`: đỏ [run 43593305401](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43593305401) (`FAIL test_police_rules.gd::test_arrival_behind_the_crook: at the distance`), xanh [run 43593392321](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43593392321) sau commit revert — qua PR #1 demo, đã đóng và xoá nhánh, không merge gì.*
**AC-03.6** `[M]` Job `guards` **đỏ** khi: có file tracked > 100 MB; `android/`, `.superpowers/` hoặc `artifacts/` bị track; file trong `assets/` **ngoài allowlist** bị track — allowlist = `assets/data/`, `assets/cave2/`, `assets/places.json`, `assets/world/*.json` (dữ liệu nhỏ game + test cần, track **có chủ đích**; binary ở repo asset); hoặc tổng `assets/` track > **2.048 KB**. Cùng job cũng đỏ khi một script trong `game/` > 1.500 dòng không rỗng (P7, `Transit.gd` được miễn — xem AC-04.1).

#### US-03B — HUD chạm dùng được trên điện thoại (P3, Must)
*Là người chơi mobile, tôi muốn bấm trúng nút, nhảy được và mở hòm được — như trên PC.*

**AC-03B.1** `[G]` Mọi nút chạm có vùng bấm ≥ **88 px logic** (= 44 dp ở scale 0,5); đo bằng rect thật trong Godot + ảnh chụp trên máy Android tham chiếu.
> *Cập nhật 15/11/2026 — hoàn tác phương án A theo yêu cầu Thuong: đưa đủ 15 đĩa 90 px quanh orb về như bản `7fb15be` (2 vòng cung: inner 5 chiêu bước 52°, outer 9 glyph bước 26°, orb 114,8 px), bỏ nút "…" và trang 9 chiêu; Nhảy/E quay về miệng cung. Đánh đổi được chấp nhận: cụm 490×490 = 26% canvas. Số đo mới xem `tools/MeasureHudDiscs.gd` (bản 15 đĩa).*
**AC-03B.2** `[G]` Trên touch có nút **Nhảy** và nút **E**, chỉ hiện khi `is_touch_needed()`; bấm E mở được hòm, bắt đầu hội thoại, lên xe (3 trường hợp chạy thật).
**AC-03B.3** `[G]` Touch hiện **đủ 15 đĩa chiêu quanh orb** (2 vòng cung `RINGS` như `7fb15be`) — cả **15 chiêu** bấm được ngay một chạm, không nút "…", không trang giấu chiêu; bàn phím **ẩn cả vòng** (phím số mới có nghĩa). Không có hàng 15 ô riêng nào. *(Hoàn tác phương án A 15/11/2026 theo yêu cầu Thuong: giấu 9 chiêu sau một trang là thao tác vô dụng trong lúc combat.)*
> *Ghi chú lịch sử — chốt 14/11/2026: phương án A từng làm ở `b873abc` (W1.8d) vì bản 15 đĩa 90 px phủ 26,1% canvas (490×490) và đè la bàn nhiệm vụ; 15/11/2026 Thuong chốt đánh đổi đó đáng giá để mọi chiêu bấm được ngay một chạm, hoàn tác về `7fb15be`.*
**AC-03B.4** `[G]` Thanh đáy và joystick cách mép màn hình ≥ **48 dp** (ngoài vùng gesture hệ điều hành).
> *Trạng thái 15/11/2026, đo tại `330ce43` bằng `tools/MeasureHudDiscs.gd`:* **đạt** — `EDGE MEASURE: jump 96.0/200.0, interact 96.0/96.0, joystick 96.0 left, nearest disc 6.4 px, failures: 0`. Cụm Nhảy/E giờ cách mép phải/mép đáy **96 px logic = 48 dp** (trước đó `GAP := 24` px = 12 dp); joystick 96 px cả trái lẫn đáy (W1.8c giữ nguyên). **Vì sao phải nâng vòng:** `GAP` 24→96 (`GameHUD.gd:27`) đẩy cặp Nhảy/E ra khỏi hai cạnh thì cụm đè lên vòng chiêu — nên `CombatHUD` nâng `EDGE` **12→50**, dịch cả vòng 15 đĩa **38 px theo đường chéo** để miệng cung vẫn chứa được cặp nút mà không chạm đĩa/orb; `ACTION_STEP` **110→104** giữ cặp nút yên trong miệng cung. Cổng sau fix: `run_tests 1220 run, 0 failed` + ParseCheckAll 281/0 + check_docs OK (CI `330ce43` xanh 5/5 — run `43699285921`). **Điểm còn phải theo dõi (không tuyên bố hết rủi ro):** đĩa heal giờ cách panel thẻ nhiệm vụ chỉ **~2,5 px** (trước fix: 50 px) — không chồng nhưng rất sát; đụng `CombatHUD`/`QuestHud` lần nữa phải đo lại đoạn này. Số đo cũ `b873abc` (v2.6) chỉ còn giá trị lịch sử.
**AC-03B.5** `[M]` Chỉ sửa **4 file**: `GameHUD.gd`, `game/CombatHUD.gd`, `game/ui/MapPanel.gd`, `game/HudRadialLayout.gd`; `project.godot` **không đổi** (không đổi stretch mode/aspect — đổi cũng không cứu, xem §1.9 U2).
> *Vì sao 4 file:* đường kính nút hành động **không nằm trong `GameHUD.gd`** mà ở `game/HudRadialLayout.gd:9` `const BUTTON := 60.0`; `ring_position()` trừ `BUTTON * 0.5` để căn tâm, nên sửa ở call-site `GameHUD.gd:402–404` sẽ **lệch cả vòng chiêu**. Đổi hằng số ở nguồn là cách duy nhất giữ vòng chiêu tròn.
**AC-03B.6** `[T]` `run_tests.gd` vẫn `TESTS PASSED: <min_tests> run, 0 failed` sau khi sửa 4 file HUD (đang **1.220**; tại `330ce43`: `1220 run, 0 failed, 0 skipped`).

#### US-04 — Tách `SceneRebuilder.gd` không đổi hành vi (P4, Must)
*Là dev, tôi muốn sửa camera hay quick travel mà không sợ file 4.967 LOC.*

**AC-04.1** `[M]` **Mốc tách `SceneRebuilder.gd` (đo cả hai đơn vị):** cuối **R1** (sau vòng S1–S5) file còn **≤ 3.000 dòng vật lý** (≈ 2.550 LOC); cuối **R2** (sau vòng S6/S7) còn **≤ 1.500 LOC**. Mỗi file **mới** sinh ra từ việc tách ≤ **800 LOC**. Mọi file `.gd` khác trong `game/` ≤ **1.500 LOC** — **đơn vị = dòng không rỗng**, đo bằng `python -c "sum(1 for l in open(f,'rb').read().split(b'\n') if l.strip())"`. Ngoại lệ duy nhất: `game/world/Transit.gd` (**1.507 LOC / 1.643 dòng vật lý**) phải xuống ≤ 1.500 LOC trong W1.5; nếu không, AC này **fail** (hiện đã fail sẵn, không phải xanh).
> *Vì sao mốc đổi so với v2.2:* S1–S5 chỉ chuyển được **2.729 dòng vật lý**, để lại ~2.550 LOC — mốc "≤ 1.500 LOC trong R1" **không thể đạt**. Bảng cộng dòng đầy đủ ở ADR-04, `TECH-PLAN.md`.
> *Vì sao ghi đơn vị:* đo theo **dòng vật lý** thì 7 file vượt 1.500 (`Enemy.gd` 1.670, `Transit.gd` 1.643, `Bicycle.gd` 1.632, `Railway.gd` 1.595, `Cave.gd` 1.588, `WorldTown.gd` 1.567, `Vehicles.gd` 1.530). Đây là nợ thật, nhưng **ngoài phạm vi R1** — ghi nhận ở §1.2, không đưa vào AC để tránh biến R1 thành cuộc tái cấu trúc 7 file.

**AC-04.2** `[M]` `ParseCheckAll.gd` (xem AC-03.2) báo `failures: 0` trên **phạm vi quét của nó** (`game/` + `ui/` + script gốc; không gồm `tests/`, `tools/`); grep log không có `SCRIPT ERROR`.
**AC-04.3** `[M]` `run_tests.gd` vẫn `TESTS PASSED: 1114 run, 0 failed`.
**AC-04.4** `[G]` Golden path 12 mục (Phụ lục A) chạy hết, không mục nào fail; log + ảnh trong `artifacts/golden/`.
**AC-04.5** `[M]` Mỗi bước tách là 1 commit riêng, diff chỉ di chuyển code (không đổi biểu thức, không đổi thứ tự gọi).

#### US-05 — Tài liệu khớp thực tế (P4, Must)
**AC-05.1** ✅ `[M]` `CLAUDE.md` dòng 52 ghi đúng git repo + remote + danh sách versioned.
**AC-05.2** `[M]` `README.md` ghi **số test đúng** ở badge và phần Kiểm thử — **1.220**, khớp `min_tests.txt` (README badge 1.220 tại `330ce43`; chuỗi bump: `f11479d` → 1.189, `550aa2f` → 1.211, `b6ee501` → 1.213, `88a7621` → 1.220).
**AC-05.3** `[M]` `README.md` không còn câu "Chất lượng đồ hoạ đổi trong menu Cài đặt"; thay bằng mô tả `AutoQuality`.
**AC-05.4** `[M]` `2026-09-30-plan6-story.md` được tick đủ 16/16 hoặc ghi rõ "đã ship, plan không cập nhật".
**AC-05.5** `[M]` `README.md` có mục "Tải asset" trỏ `fetch_assets.ps1` + GitLab; người mới làm theo chạy được.

### Phase B — Album & Nhật ký

#### US-06 — Xem bộ sưu tập (P2, Must)
*Là người chơi nhỏ, tôi muốn thấy mình đã bắt được cá gì, hái hoa nào, còn thiếu gì.*

**AC-06.1** `[G]` Từ Sổ tay mở được tab **Bộ sưu tập**, không cần điều kiện tiến trình.
**AC-06.2** `[G]` Album có đúng **6 tab dọc**: 5 nhóm sưu tầm (**Cá, Hoa & cây, Côn trùng, Vật phẩm hang, Tem**) + **Nhật ký**; mỗi tab sưu tầm hiện `đã gặp / tổng` và có **≥ 8 mục** (R1: 8 mục/nhóm = 40 mục). Tab **Tem** là **8 tem cột mốc**, không phải 6 tem mùa — tem mùa dời R3 (xem AC-06.4). "Tổng kết mùa" là **nút ở chân rail**, không phải tab. (v2.2: sửa xung đột với AC-10.2 — xem §1.9 U1; v2.6: chốt số mục/nhóm)
**AC-06.3** `[G]` Mục đã gặp: tên + hình + ngày gặp. Mục chưa gặp: ô mờ, **không lộ tên**, có gợi ý vùng.
**AC-06.4** `[T]` Luật id tách theo **ba nhóm** (v2.10 — chốt 15/11 theo code W1.11, giữ code sửa chữ):
· **3 tab sở hữu** (`ca`, `hoa`, `vat_pham_hang`): mọi `id` phải tồn tại trong `Items.DATA` ∪ `materials.json` ∪ `pages.json` ∪ id mà `loot_tables.json` bơm ra.
· **Tab `con_trung`**: "nhìn thấy là ghi" — id côn trùng **không nằm trong `Items`/loot nên không áp** kiểm sở hữu; đường mở của tab được kiểm bằng hook test (`test_album_hooks.gd`), không đối chiếu id.
· **Tab `tem`**: `id` phải có tiền tố `tem_` và thuộc **đúng 8 id** khai trong `AlbumRules.STAMPS` (không đối chiếu items/materials — tem là tem dán sổ, không mua bán được).
`DataStore.problems()` trả rỗng. Test: `test_album_rules.gd::test_ids_exist_in_the_id_universe` + `test_data_store.gd::test_no_data_problems`. (v2.6: tách nhóm tem; v2.10: "4 tab vật phẩm" → 3 tab sở hữu + `con_trung` thoát kiểm — bản cũ bắt id côn trùng nằm trong Items là vô lý vì repo không có item côn trùng)
**AC-06.5** `[T]` `test_album_rules.gd`: gặp 2 lần đếm 1; `completion()` đúng ở 0/50/100%; state hỏng không crash.
**AC-06.6** `[G]` Mở Album khi đang hội thoại/câu đố/súng sơn → panel không mở, game không pause chồng.

#### US-07 — Ghi nhận "gặp lần đầu" (P2, Must)
*Là người chơi, câu được con cá đầu tiên thì album tự ghi, tôi không phải bấm gì.*

**AC-07.1** `[G]` Câu cá lần đầu một loài → `profile/album/ca/<id> = {day, place}`; lần 2 không đổi `day`.
**AC-07.2** `[G]` Hái hoa, **nhìn thấy** côn trùng, mở hòm hang, **dẫn xuất** tem cột mốc — mỗi nguồn ghi đúng nhóm. (v2.6: côn trùng **không bắt** — repo không có cơ chế bắt, "thấy là ghi"; tem do `album_tem_sync` suy ra, không phải "nhận")
**AC-07.3** `[M]` Ghi đi qua `service.request("album_see", ...)` / `album_tem_sync`. Guard cấm 2 thứ (v2.10 — chốt 15/11 theo code W1.13, giữ code sửa chữ): (i) chuỗi `core.data["profile"]["album"]` xuất hiện ở **mọi** file (kể cả `AlbumActions.gd` — handler đi qua service path); (ii) **ghi** path `profile/album/…` bằng `put`/`add`/`set_at`/`add_int`/`erase` **ngoài** `game/core/actions/AlbumActions.gd` (2 handler `album_see` + `album_tem_sync`). Panel **đọc** qua `get_at` để hiển thị khi mở là **hợp lệ** — luật một cửa cấm ghi, không cấm đọc. Canh: `test_album_guards.gd` (3 grep source).
**AC-07.4** `[G]` Toast nhẹ khi mục mới ("Đã ghi vào bộ sưu tập: Cá rô đồng"); **không** toast khi đã có.
**AC-07.5** `[T]` `album_see` với `kind`/`id` lạ → `ok: false`, không ghi state, không crash.

#### US-08 — Nhật ký hằng ngày (P1, Should)
*Là người chơi lớn tuổi, mỗi ngày chơi xong có một dòng như cuốn nhật ký.*

**AC-08.1** `[G]` Sau ngày có ≥ 1 sự kiện đáng kể, 6:00 hôm sau nhật ký có **đúng 1** dòng cho ngày đó — dòng của sự kiện **ưu tiên cao nhất** trong ngày (bộ đệm `profile/diary_day`, xem `TECH-PLAN.md` §6).
**AC-08.2** `[T]` Ngày không có sự kiện → không có dòng.
**AC-08.3** `[M]` Nhật ký giữ **đúng 30** dòng gần nhất; dòng cũ bị cắt. (v2.6: "tối thiểu 30" → "đúng 30", khớp `diary.json` `keep: 30`)
**AC-08.4** `[M]` Câu chữ nằm trong `assets/data/` (mẫu câu + tham số), không hardcode.
**AC-08.5** `[T]` Giả lập 3 ngày (có/không/có) → đúng 2 dòng, đúng thứ tự, đúng nội dung.

#### US-09 — Save v5 không mất tiến trình (P1, Must)
**AC-09.1** `[T]` `SaveGame.VERSION` = 5; load v4 → migrate, không mất xu/cấp/vật phẩm/nhiệm vụ/truyền thuyết.
**AC-09.2** `[T]` Save v5 round-trip: ghi → đọc → so sánh state.
**AC-09.3** `[G]` Save hỏng → vào được bằng save mới, không crash; giữ bản `.bak`.
**AC-09.4** `[T]` `test_save_v5.gd` phủ: v4 đầy đủ, v4 thiếu khoá, v5 round-trip, file rác.

#### US-10 — Chụp ảnh kỷ niệm (P1, Should — **đã chuyển sang R2** 15/11/2026, §12.3 v2.12; AC-10.1–10.4 giữ nguyên số và nội dung, thực hiện ở R2)
*Là người chơi, tôi muốn chụp lại khoảnh khắc đẹp và treo nó trong album.*

**AC-10.1** `[G]` Bật chế độ chụp bằng phím tắt/nút HUD; ẩn HUD, khoá di chuyển, có khung ngắm.
**AC-10.2** `[G]` Chụp xong ảnh vào **khối đầu tab Nhật ký** (không phải tab riêng), tối đa **12** ảnh; ảnh thứ 13 hỏi xoá ảnh cũ.
**AC-10.3** `[G]` Ảnh lưu trong save (đường dẫn + thumbnail), không phình save quá 2 MB.
**AC-10.4** `[T]` Chụp khi đang hội thoại/câu đố → không mở; state ảnh sai định dạng → bỏ qua, không crash.

### Phase C — Căn cứ bí mật

#### US-11 — Nâng cấp căn cứ 5 cấp (P1, Must)
*Là người chơi, tôi muốn có chỗ của riêng mình và thấy nó lớn dần.*

**AC-11.1** `[G]` Căn cứ cấp 1 mua được với **200 xu** + vật liệu theo `base.json`; UI xác nhận trước khi trừ.
**AC-11.2** `[G]` Đủ 5 cấp đúng giá **200 / 600 / 1.500 / 3.500 / 8.000 xu**; mỗi cấp đổi hình khối nhìn thấy được.
**AC-11.3** `[T]` Thiếu xu hoặc thiếu vật liệu → `ok: false`, **không** trừ gì (atomic).
**AC-11.4** `[T]` Nâng cấp khi đã cấp 5 → `ok: false, error: max_level`.
**AC-11.5** `[G]` State `profile/base = {level, built_day}`; load lại save vẫn đúng cấp.
**AC-11.6** `[T]` `BaseRules.cost(n)` khớp `base.json`; test cho cả 5 cấp.

#### US-12 — Xưởng chế đồ (P1, Must) — chỗ tiêu cho vật liệu
*Là người chơi, tôi nhặt tre với đá cả buổi, giờ tôi muốn đổi chúng thành thứ dùng được.*

**AC-12.1** `[G]` Căn cứ cấp ≥ 2 mở xưởng chế; dưới cấp đó panel báo "cần nâng cấp".
**AC-12.2** `[G]` Chế được ≥ **6** món từ `crafts.json` (trang trí, dụng cụ, đồ ăn); mỗi món hiện công thức + số lượng đang có.
**AC-12.3** `[T]` Chế đủ nguyên liệu → trừ đúng vật liệu, thêm đúng vật phẩm; thiếu → `ok: false`, không trừ.
**AC-12.4** `[M]` **Không còn vật liệu chết:** có ≥ 1 công thức dùng mỗi loại trong 6 loại (`tre`, `go`, `day_thung`, `sat_vun`, `da_mau`, `ngoc_hang`); test đối chiếu.
**AC-12.5** `[T]` Công thức trỏ nguyên liệu không tồn tại → `DataStore.problems()` báo, panel bỏ qua món đó.

#### US-13 — Tủ trưng bày (P2, Must)
*Là người chơi nhỏ, tôi muốn khoe con cá hiếm nhất của mình.*

**AC-13.1** `[G]` Căn cứ cấp ≥ 3 mở tủ; chọn được 1 mục từ Album để trưng bày.
**AC-13.2** `[G]` Tủ hiện đúng hình + tên mục đã chọn; đổi mục thì đổi ngay.
**AC-13.3** `[T]` Chọn mục chưa gặp hoặc id lạ → `ok: false`, giữ mục cũ.
**AC-13.4** `[G]` Album rỗng → tủ hiện ô trống có gợi ý, không crash.

#### US-14 — Giường nghỉ & bản đồ kho báu (P1, Should)
**AC-14.1** `[G]` Ngủ ở căn cứ: hồi thể lực, lưu game, chuyển ngày như ngủ ở nhà.
**AC-14.2** `[G]` Bản đồ kho báu (cấp ≥ 4) đánh dấu **3** điểm kho báu chưa mở; mở rồi thì dấu biến mất.
**AC-14.3** `[T]` Bản đồ không lộ điểm đã mở; không lộ quá 3 điểm cùng lúc.

#### US-15 — Bạn bè ghé chơi (P1, Should)
*Là người chơi, tôi muốn căn cứ có người đến chơi, không chỉ là cái chòi trống.*

**AC-15.1** `[G]` Căn cứ cấp ≥ 2: mỗi ngày có **1** trong 3 bạn ghé theo lịch (chiều/tối), có thoại riêng.
**AC-15.2** `[G]` Nói chuyện với bạn → +Affinity, có trần 1 lần/ngày/bạn.
**AC-15.3** `[T]` Gọi 2 lần trong cùng ngày → lần 2 không cộng Affinity.
**AC-15.4** `[G]` Bạn không kẹt trong hình khối căn cứ; rời đi đúng giờ.

#### US-16 — Save v6 (P1, Must)
**AC-16.1** `[T]` `SaveGame.VERSION` = 6; v4 → v6 và v5 → v6 đều migrate đúng.
**AC-16.2** `[T]` Round-trip v6; save v6 thiếu khoá `base`/`crafts` → bù mặc định, không crash.
**AC-16.3** `[G]` Người chơi cũ mở game sau cập nhật: cấp, xu, vật phẩm, album, nhiệm vụ nguyên vẹn.
**AC-16.5** `[T]` Round-trip v7; save v6 thiếu khoá `vehicles`/`festival`/`stamps` → bù mặc định, không crash; `.bak` trước khi ghi.
> *Về số AC-16.4:* số này **không tồn tại** ở bất kỳ tài liệu nào trong repo (đã grep toàn bộ `*.md`) — dãy nhảy 16.3 → 16.5, không phải một AC bị mất nội dung. Giữ nguyên số hiện có để không phá tham chiếu chéo; AC-16.5 là hạng mục **save v7** dù đang nằm trong US-16 tên "Save v6" (đổi tên US khi R2 mở save v7).

### Phase D — Hang tầng 2–3 + 9 mini-game

#### US-17 — 8 cơ chế mini-game mới (P2, Must)
*Là người chơi, tôi muốn mỗi hòm là một câu đố khác nhau, không phải 4 kiểu lặp lại.*

**AC-17.1** `[T]` Mỗi loại mới có `Rules.generate/verify` thuần + test: cùng `seed` → cùng đề; `verify` đúng/sai chính xác.
**AC-17.2** `[G]` Mỗi loại chơi được bằng chuột + bàn phím **và** chạm (kéo/thả hoặc chạm), không cần phím tắt riêng.
**AC-17.3** `[G]` Giải sai → hòm khoá **60 giây** và **đổi đề** ở lần mở sau.
**AC-17.4** `[T]` `puzzles.json` có đủ **5 bậc** cho cả 12 loại cơ chế; `DataStore.problems()` rỗng.
**AC-17.5** `[T]` `resolved_tier(kind, "quy")` trả `"quy"` khi bậc đó tồn tại; nếu thiếu → trả `""` + lỗi, **không hạ bậc**.
**AC-17.6** `[G]` Hòm Quý ra đề Quý (đo bằng `puzzle.tier` trong phản hồi service).

#### US-18 — Hòm Huyền thoại (P1, Should)
*Là người chơi, tôi muốn một phần thưởng xứng với công sức cả mùa.*

**AC-18.1** `[G]` Hòm Huyền thoại yêu cầu **3 mini-game liên tiếp** trong giới hạn thời gian hiển thị rõ.
**AC-18.2** `[G]` Sai giữa chuỗi → khoá 60 giây, chuỗi reset về câu 1 (không mất vật phẩm).
**AC-18.3** `[T]` Phần thưởng luôn ở bậc Huyền thoại, không bị pity hạ bậc.
**AC-18.4** `[G]` Chỉ tồn tại **1** hòm Huyền thoại trong hang tầng 3; mở rồi không mở lại.

#### US-19 — Hang tầng 2 (P1, Must)
*Là người chơi, tôi muốn hang sâu hơn, không phải 7 phòng rồi hết.*

**AC-19.1** `[G]` Vào tầng 2 từ tầng 1 bằng lối rõ ràng (không cần quick travel dev).
**AC-19.2** `[G]` Tầng 2 có **8–10 phòng**, **1 trại nghỉ**, **3–5 nhánh**, ≥ 1 lối tắt một chiều, ≥ 1 tường giả.
**AC-19.3** `[G]` Tường giả mở được bằng cách bắn công tắc bằng ná hoặc soi đèn pin.
**AC-19.4** `[G]` Có **5 hòm** (Thường → Quý); mỗi hòm dùng mini-game khác nhau.
**AC-19.5** `[M]` `cave_rooms_2.json` hợp lệ; không phòng nào chồng lên phòng khác; mọi phòng nối được từ lối vào.
**AC-19.6** `[G]` Trại nghỉ: hồi sinh, lưu, dịch chuyển về làng; dùng được sau khi ngất.

#### US-20 — Hang tầng 3 + 2 bẫy mới (P1, Must)
**AC-20.1** `[G]` Tầng 3 có 8–10 phòng, 1 trại, hòm Huyền thoại, và **đá khắc** (vật phẩm mở cổng dịch chuyển).
**AC-20.2** `[G]` Bẫy **sàn sập**: đứng lên → rơi xuống hồ ngầm tầng dưới, không mất đồ, không kẹt.
**AC-20.3** `[G]` Bẫy **khí ngủ**: màn hình mờ + đi chậm 5 giây, hết thì hồi; không giết người chơi.
**AC-20.4** `[T]` `TrapRules` có 6 loại; cooldown và điều kiện kích hoạt có test.
**AC-20.5** `[G]` Ngất trong hang → tỉnh ở trại gần nhất, không mất KN.

#### US-21 — Bọn săn kho báu lậu (P1, Should)
**AC-21.1** `[G]` Ở tầng 2–3 có kẻ tranh hòm; vô hiệu hoá theo luật `SubdueRules` (không máu).
**AC-21.2** `[G]` Vô hiệu hoá xong → công an tới nhận (đi bộ nếu xe không vào được) → thưởng xu + huy hiệu.
**AC-21.3** `[T]` Không trói kịp → kẻ tỉnh và bỏ chạy, không kẹt vĩnh viễn trong hình học.

### Phase E — Phương tiện & di chuyển

#### US-22 — Xe đạp địa hình (P2, Should)
**AC-22.1** `[G]` Thắng giải đua đèo → xưởng xe tặng xe địa hình; khác xe hiện có ở leo dốc và tốc độ.
**AC-22.2** `[G]` Xe leo được dốc mà xe cũ phải xuống dắt; không xuyên địa hình ở 3 cung đường thử.
**AC-22.3** `[G]` Xe không bao giờ mất: bỏ quá 400 m hoặc rơi nước → sáng hôm sau ở sân nhà; trả 10 xu để gọi ngay.

#### US-23 — Diều lượn (P1, Must)
*Là người chơi, tôi muốn thả diều từ đỉnh núi và bay qua thung lũng.*

**AC-23.1** `[G]` Mở bằng chuỗi cắm cờ đỉnh; chỉ thả được từ đỉnh có gió (HUD hiện hướng gió).
**AC-23.2** `[G]` Lượn có quán tính, mất độ cao dần, không bay ngược gió vô hạn.
**AC-23.3** `[G]` Hạ cánh: chạm đất an toàn, không sát thương; hạ xuống nước → ướt và về bờ.
**AC-23.4** `[G]` Thoát giữa chừng (phím/nút) → về điểm an toàn gần nhất, không rơi tự do.
**AC-23.5** `[T]` `GliderRules` thuần: đường bay theo gió + seed tái lập được.

#### US-24 — Thuyền thúng (P1, Must)
**AC-24.1** `[G]` Mở bằng chuỗi dọn sông; đặt/xuống thuyền ở sông và biển gần bờ.
**AC-24.2** `[G]` Thuyền chỉ đi trên nước; chạm bờ thì dừng, không leo lên đất.
**AC-24.3** `[G]` Sóng lớn (mùa mưa bão/thời tiết mưa) → thuyền lật, người chơi về bờ, không mất đồ.
**AC-24.4** `[G]` Không kẹt dưới đáy biển/trong hình học; có nút "về bờ" luôn dùng được.
**AC-24.5** `[T]` `BoatRules` thuần: lực đẩy, cản nước, ngưỡng lật có test.

#### US-25 — Cân đẩu vân (P1, Must)
**AC-25.1** `[G]` Mở bằng chuỗi "Truyền nhân Tề Thiên": 3 lông khỉ vàng trong hang + câu đố miếu đỉnh.
**AC-25.2** `[G]` Bay bằng mây ngũ sắc, thay chiêu Bay cũ; tốc độ/độ cao không kém chiêu cũ.
**AC-25.3** `[G]` Người chơi đã có chiêu Bay trước cập nhật được **tặng** Cân đẩu vân, không phải làm lại chuỗi (migration).
**AC-25.4** `[G]` Không bay xuyên địa hình; chạm trần hang thì dừng.

#### US-26 — 5 cổng đá cổ (P1, Must)
**AC-26.1** `[G]` Có đúng **5** cổng: làng, thác, đỉnh núi, thành phố, biển; mỗi cổng có câu đố nhỏ riêng.
**AC-26.2** `[G]` Kích hoạt cổng cần đá khắc tương ứng; chưa có → báo thiếu, không mở.
**AC-26.3** `[G]` Dịch chuyển chỉ giữa 2 cổng **đã kích hoạt**, tốn nội lực theo khoảng cách; hết nội lực → không đi.
**AC-26.4** `[G]` Không dịch chuyển khi đang trong hội thoại/câu đố/trên phương tiện khác; không kẹt ở đầu nhận.
**AC-26.5** `[T]` `GateRules` thuần: chi phí, điều kiện, danh sách đích hợp lệ có test.

### Phase F — Lễ hội & Tổng kết mùa

#### US-27 — Tuần lễ hội ngày 29–35 (P1, Must)
*Là người chơi, tôi muốn mùa có cao trào, không phải 35 ngày giống nhau.*

**AC-27.1** `[G]` Từ ngày 29, làng đổi trang trí, có chợ đêm và **4 hoạt động thi**: đua thuyền/xe đạp, bóng đá, thả diều, bắn ná.
**AC-27.2** `[G]` Mỗi hoạt động thi được ≥ 1 lần/ngày, có bảng điểm hiện trong ngày.
**AC-27.3** `[G]` Đêm có pháo hoa; không giật lag quá 10% FPS so với đêm thường.
**AC-27.4** `[G]` Ngày 35 kết thúc lễ hội; ngày 36 quay vòng mùa theo `seasons.json`.
**AC-27.5** `[T]` `SeasonRules` vẫn đúng: ngày 29–35 `festival = true`, ngày 36 sai; test biên 28/29/35/36.

#### US-28 — Cửa hàng tem mùa (P1, Must) — chỗ tiêu cho tem
**AC-28.1** `[G]` Chợ đêm có quầy tem: ≥ 6 món (trang phục, trang trí, danh hiệu), giá bằng tem.
**AC-28.2** `[G]` Mua được khi đủ tem; mua xong trừ đúng, món đã mua không mua lại.
**AC-28.3** `[G]` Hết mùa: tem còn lại **mất**, đồ đã mua **giữ** (đúng spec §3).
**AC-28.4** `[T]` Mua khi thiếu tem → `ok: false`, không trừ; mua trùng → `already_owned`.

#### US-29 — Tổng kết mùa & danh hiệu (P1, Must)
**AC-29.1** `[G]` Khi chuyển mùa, hiện trang tổng kết: số nhiệm vụ xong, xu kiếm, mục album mới, số bạn thân, điểm lễ hội.
**AC-29.2** `[G]` Trang tổng kết cấp **1 danh hiệu** theo thành tích (≥ 3 mức), danh hiệu lưu vào hồ sơ.
**AC-29.3** `[G]` Tiến trình giữ lại đúng spec §3: cấp, căn cứ, album, vũ khí, bí kíp, phương tiện, quan hệ, trang phục.
**AC-29.4** `[T]` Người chơi chưa gặp mục nào → trang vẫn mở, hiện 0, không chia cho 0.

#### US-30 — Không còn tiền chết (P1, Must) — AC tổng của "không rời rạc"
**AC-30.1** `[M]` Bảng đối chiếu trong PRD §1.5: cả 6 vòng lặp đều có nguồn **và** chỗ tiêu; test kinh tế khẳng định mỗi loại tiền tệ có ≥ 1 lệnh chi.
**AC-30.2** `[T]` Test mô phỏng 1 giờ chơi: nhặt vật liệu → nâng cấp/chế → có thay đổi state nhìn thấy được.
**AC-30.3** `[G]` Chơi 30 phút từ save mới: mở được Album, thấy nhật ký, thấy căn cứ (nếu đủ xu), thấy 1 hòm mới.

---

## 7. Sơ đồ Mermaid

### 7.1 Lộ trình 3 release

```mermaid
flowchart LR
    A["A. Đóng gói và Ổn định<br/>3 tuần<br/>CI, asset mobile, tách file"] --> B["B. Album và Nhật ký<br/>3 tuần<br/>save v5"]
    B --> R1{"R1<br/>Nền và Sổ tay<br/>tuần 0-6"}
    R1 --> C["C. Căn cứ bí mật<br/>4 tuần<br/>vật liệu có chỗ tiêu"]
    C --> D["D. Hang tầng 2-3<br/>+ 9 mini-game<br/>6 tuần"]
    D --> R2{"R2<br/>Thế giới sâu<br/>tuần 6-16"}
    R2 --> E["E. Phương tiện<br/>4 tuần"]
    E --> F["F. Lễ hội và Tổng kết mùa<br/>3 tuần"]
    F --> R3{"R3<br/>Mùa hè trọn vẹn<br/>tuần 16-23"}
    R3 --> P["Production-ready Mùa 1<br/>5 trụ cột đóng đủ"]
    P -.-> R4["R4 backlog<br/>vũ khí, chương 2-3, mùa 2-6"]
```

### 7.2 Sáu vòng lặp sau khi đóng

```mermaid
flowchart TD
    M1["Nhặt vật liệu<br/>hang, sông, bẫy"] --> C1["Căn cứ 5 cấp"]
    M1 --> C2["Xưởng chế đồ"]
    C1 --> C3["Mở tủ, giường, bản đồ"]
    C2 --> C4["Trang trí, dụng cụ, đồ ăn"]
    S1["Tem từ truyền thuyết"] --> F1["Chợ tem mùa"]
    S2["Tem từ lễ hội ngày 29-35"] --> F1
    F1 --> F2["Trang phục, danh hiệu"]
    X1["Xu từ việc, bán cá"] --> C1
    X1 --> F3["Chợ phiên, đồ ăn, đạn"]
    A1["Gặp loài, mở hòm, nhận tem"] --> B1["Album 6 tab<br/>5 nhóm + Nhật ký"]
    B1 --> C3
    B1 --> F4["Trang tổng kết mùa"]
    F2 --> F4
```

### 7.3 Nâng cấp căn cứ (tuần tự, atomic)

```mermaid
sequenceDiagram
    participant P as Người chơi
    participant UI as BasePanel
    participant SVC as LocalService
    participant R as BaseRules
    participant ST as CoreState

    P->>UI: bấm "Nâng cấp"
    UI->>SVC: await request("base_upgrade", {})
    SVC->>R: can_upgrade(state)
    alt đang ở cấp 5
        R-->>SVC: max_level
        SVC-->>UI: ok false, error max_level
    else thiếu xu hoặc vật liệu
        R-->>SVC: cannot_afford
        SVC-->>UI: ok false, error cannot_afford
    else đủ điều kiện
        R-->>SVC: cost của cấp kế
        SVC->>ST: trừ xu, trừ vật liệu, đặt level
        SVC-->>UI: ok true, events nâng cấp
        UI->>P: hiện căn cứ cấp mới
    end
```

### 7.4 Một hòm mới (áp dụng cho cả 9 mini-game)

```mermaid
sequenceDiagram
    participant P as Người chơi
    participant H as CaveChests
    participant SVC as LocalService
    participant PR as PuzzleRules
    participant PS as PuzzleScene mới

    P->>H: tương tác hòm
    H->>SVC: await request("chest_puzzle", {id})
    SVC->>PR: generate(kind, tier, seed gồm attempt)
    PR-->>SVC: puzzle đã bỏ khoá "_"
    SVC-->>H: ok true, puzzle
    H->>PS: mở cảnh chơi, khoá điều khiển nhân vật
    P->>PS: giải và gửi đáp án
    PS->>SVC: await request("chest_try", {id, answer})
    alt đúng
        SVC-->>H: ok true, loot, toast
        H->>P: mở hòm, nhận đồ
    else sai
        SVC-->>H: ok false, wait 60
        H->>P: hòm khoá 60 giây, đề đổi lần sau
    end
```

### 7.5 Trạng thái một phương tiện

```mermaid
stateDiagram-v2
    [*] --> Khoa: chưa làm chuỗi
    Khoa --> SanSang: hoàn thành chuỗi nhiệm vụ
    SanSang --> DangDung: E để dùng
    DangDung --> SanSang: E để xuống
    DangDung --> GapSuCo: rơi nước, lật, hết nội lực
    GapSuCo --> SanSang: về điểm an toàn, không mất đồ
    SanSang --> [*]: hết mùa vẫn giữ
    note right of Khoa
        Diều: cần đỉnh có gió
        Thuyền: cần mặt nước
        Cân đẩu vân: thay chiêu Bay
    end note
```

---

## 8. Edge cases

| # | Phase | Tình huống | Hành vi mong đợi | Kiểm bằng |
|---|---|---|---|---|
| E1 | A | `fetch_assets` chạy khi đã có asset | Không tải lại, in `checksum OK` | AC-02.1 |
| E2 | A | Checksum sai / tải dở | Dừng, báo rõ file nào, không ghi đè asset đang dùng | AC-02.1 |
| E3 | A | Tối ưu làm texture mờ ở cảnh đêm | Hoàn nguyên texture đó, ghi ngoại lệ vào `ASSET-OPT.md` | AC-02.4/02.5 |
| E4 | A | APK vẫn > 1,0 GB sau tối ưu | Không release; báo rõ nhóm nào còn nặng, cắt LOD/decimate tiếp | AC-02.3 |
| E5 | A | CI chạy trên máy không GPU | Chỉ `--headless`; không gọi `VerifyGame`/capture | AC-03.1 |
| E6 | A | Runner đổi hành vi exit code | CI vẫn đúng vì đọc stdout | AC-03.3/03.4 |
| E7 | A | `git add .` nuốt `android/build` | `.gitignore` chặn; CI kiểm `git ls-files android` rỗng | AC-03.6 |
| E8 | A | Tách file làm mất thứ tự khởi tạo | Test + golden path bắt; revert bước đó, không sửa tiếp | AC-04.3/04.4 |
| E9 | B | `album_see` với id lạ | `ok: false`, không ghi state, không crash | AC-07.5 |
| E10 | B | Câu cùng loài cá lần 2 | Không mục mới, không toast, không đổi `day` | AC-06.5/07.4 |
| E11 | B | Đổi ngày máy về quá khứ | Nhật ký không ghi trùng ngày; album không mất mục | test ngày giảm |
| E12 | B | Mở Album khi đang câu đố/hội thoại | Panel không mở, không pause chồng | AC-06.6 |
| E13 | B | Mở Album đúng lúc `new_day` | Không 2 dòng nhật ký cho 1 ngày | test gọi 2 lần liền |
| E14 | B | Save v4 thiếu khoá `album`/`diary` | Migration bù rỗng, không crash | AC-09.1 |
| E15 | B | Ảnh chụp thứ 13 | Hỏi xoá ảnh cũ, không tự xoá | AC-10.2 |
| E16 | C | Thiếu 1 vật liệu khi nâng cấp | `ok: false`, **không trừ xu** (atomic) | AC-11.3 |
| E17 | C | Nâng cấp khi đang ở cấp 5 | `max_level`, không trừ | AC-11.4 |
| E18 | C | Chế món khi túi đầy | `ok: false`, không trừ nguyên liệu | AC-12.3 |
| E19 | C | Bạn ghé chơi lúc người chơi đang ngủ | Không spawn chồng; hôm sau mới ghé | AC-15.1 |
| E20 | C | Save v5 có `base` sai kiểu (chuỗi) | Bỏ qua phần hỏng, giữ phần còn lại, log 1 dòng | AC-16.2 |
| E21 | D | Hòm Quý nhưng `puzzles.json` thiếu bậc Quý | `ok: false` + lỗi rõ, **không** âm thầm ra đề Thường | AC-17.5 |
| E22 | D | Giải sai rồi thoát cảnh giữa chừng | Hòm vẫn khoá 60 giây; lần sau đề khác | AC-17.3 |
| E23 | D | Sàn sập làm rơi ra ngoài hình học hang | Đẩy về phòng gần nhất, không mất đồ | AC-20.2 |
| E24 | D | Người chơi chơi mini-game bằng chạm | Mọi loại chơi được không cần bàn phím | AC-17.2 |
| E25 | D | Kẻ săn kho báu bị kẹt trong tường | Tự giải phóng sau 10 giây hoặc teleport về điểm spawn | AC-21.3 |
| E26 | E | Thả diều khi hết gió | Không cất cánh, HUD báo "chờ gió" | AC-23.1 |
| E27 | E | Hạ cánh xuống mái nhà/vực | Về điểm an toàn gần nhất, không sát thương | AC-23.3/23.4 |
| E28 | E | Thuyền lật giữa biển xa bờ | Về bờ an toàn, không mất đồ, thuyền hồi sau 1 ngày | AC-24.3/24.4 |
| E29 | E | Dịch chuyển khi hết nội lực | `ok: false`, đứng yên tại cổng | AC-26.3 |
| E30 | E | Người chơi có chiêu Bay từ save cũ | Được tặng Cân đẩu vân khi migrate, không phải làm lại chuỗi | AC-25.3 |
| E31 | F | Lễ hội nhưng người chơi vào giữa tuần 29 | Tham gia phần còn lại, không lỡ toàn bộ | AC-27.1 |
| E32 | F | Hết mùa khi đang trong lễ hội | Tổng kết chạy sau khi rời hoạt động, không cắt giữa cảnh thi | AC-29.1 |
| E33 | F | Mua món tem đã mua | `already_owned`, không trừ tem | AC-28.4 |
| E34 | F | Đổi ngày máy để ăn tem 2 lần | Trần ngày theo `core_day_index()`, không cày lại được | test trần |
| E35 | F | Người chơi chưa gặp mục album nào | Trang tổng kết hiện 0, không chia cho 0 | AC-29.4 |
| E36 | All | Save hỏng giữa 2 phiên bản | Vào game mới, giữ `.bak`, không crash | AC-09.3/16.3 |

---

## 9. Rủi ro & giả định

### 9.1 Rủi ro

| Mã | Rủi ro | Xác suất | Tác động | Giảm thiểu |
|---|---|---|---|---|
| G1 | Tách `SceneRebuilder.gd` gây hồi quy khó tìm | TB | Cao | 1 commit/bước; test + golden path mỗi bước; bước đỏ thì revert |
| G2 | Instance GitLab self-hosted không geo/HA — mất máy là mất asset gốc | TB | Cao | Đã chốt bundle + `SHA256SUMS`; **giữ bản asset gốc trên máy dev** + 1 ổ ngoài; phương án dự phòng: chia pack theo vùng |
| G3 | Tối ưu không đưa APK xuống ≤ 1,0 GB mà không giảm chất lượng | TB | Cao | Ưu tiên LOD + decimate + dedupe trước khi giảm texture; nếu vẫn không đạt thì chia asset theo tiến trình tải (nêu ở W1.3, cần duyệt lại) |
| G4 | CI đỏ vì exit code | Thấp | TB | Đo hôm nay exit 0; vẫn parse stdout |
| G5 | Album thành danh sách chết | TB | TB | Gắn thưởng khi hoàn thành bộ + tủ trưng bày (C) + trang tổng kết (F) |
| G6 | Phình phạm vi giữa chừng | Cao | Cao | OUT §5.7 là chốt; mọi thêm mới phải sửa PRD và duyệt lại |
| G7 | Save v5/v6 làm hỏng save người chơi thật | Thấp | Rất cao | Migration có test v4/v5; giữ `.bak`; không đổi nghĩa khoá cũ |
| G8 | Hang tầng 2–3 vượt công vì pipeline bake | TB | Cao | Tái dùng khung `SecretCave` + `cave_rooms.json`; không đổi pipeline bake thế giới |
| G9 | Phương tiện đụng `PlayerController` + camera (vùng dễ vỡ) | Cao | Cao | Chỉ làm sau W1.5 (đã tách); mỗi phương tiện 1 Rules riêng, không sửa chung |
| G10 | Căn cứ 8.000 xu quá xa với nhịp 200–300 xu/giờ | TB | TB | Đo nhịp thật trong R2; nếu cấp 5 cần > 30 giờ thì hạ giá hoặc thêm nguồn vật liệu |
| G11 | 9 mini-game nhàm, trùng cơ chế | TB | TB | Mỗi loại 1 cơ chế khác nhau (kéo, xoay, cân, ánh sáng, xếp, đẩy); playtest 3 người trước khi làm đợt 2 |
| G12 | Lễ hội khó test vì phụ thuộc ngày thật | Cao | TB | Thêm chế độ tua ngày trong `VerifyGame`/debug (không đưa vào bản phát hành) |
| G13 | Mini-game mới không chơi được bằng chạm | TB | Cao (mobile) | AC-17.2 bắt buộc chạm; test trên thiết bị tham chiếu mỗi đợt |
| G14 | 9 mini-game + 2 tầng hang làm nổ số test, chậm CI | TB | TB | Shard test (đã có `test_parallel.py`); CI giữ < 10 phút |

### 9.2 Giả định (cần kiểm chứng)

| # | Giả định | Kiểm bởi |
|---|---|---|
| A1 | Người chơi muốn bộ sưu tập và căn cứ | **[giả định]** — chưa có dữ liệu người chơi; thử 3–5 người sau R1 |
| A2 | Asset tách khỏi repo vẫn dựng lại được | clone khô ở AC-01.5 |
| A3 | Tách `SceneRebuilder` không cần đổi API nội bộ | đọc kỹ trước; nếu phải đổi thì chia nhỏ hơn |
| A4 | 1.220 test là baseline đúng, không skip ngầm | runner + CI in đủ run + skipped (1079 + 141 = 1.220 tại `330ce43`); xác nhận không có `--only` mặc định |
| A5 | APK ≤ 1,0 GB đạt được mà mắt thường không thấy khác | đo A/B ở AC-02.4; nếu không đạt, xem G3 |
| A6 | Nhịp 200–300 xu/giờ vẫn đúng sau khi thêm C | đo trong R2 (G10) |
| A7 | Người chơi chấp nhận 1 mùa 35 ngày là "đủ dài" | **[giả định]** — cần thử với người chơi thật |
| A8 | Nội dung tiếng Việt trong `assets/data` hiển thị đúng trên mọi nền tảng | kiểm bằng ảnh chụp UI trên Android + Windows |

---

## 10. Quyết định đã chốt (2026-11-14)

### Q1 — Phạm vi? → **ĐÃ CHỐT: tất cả A→F, một lộ trình tới production**

Không còn "A + B rồi tính". Toàn bộ khoảng trống gameplay nằm trong roadmap: 9 mini-game (D), hang tầng 2–3 (D), căn cứ (C), 4 phương tiện (E), lễ hội + chợ tem + tổng kết (F), và các mục ngoài A–E (vũ khí, truyện chương 2–3, mùa 2–6) nằm ở **R4 backlog** — có tên, có ước lượng, không bị bỏ sót.

### Q2 — Asset 2 GB lên repo thế nào? → **ĐÃ CHỐT: GitLab + tối ưu cho mobile**

- Source giữ GitHub (`github.com/1bilstar/mua-he-nam-ay`); **asset sang repo GitLab riêng**, tải bằng `tools/fetch_assets.ps1` + checksum.
- **Bắt buộc tối ưu dung lượng cho mobile, không giảm chất lượng**: mục tiêu APK **≤ 1,0 GB** (từ 1.735 MB), kiểm bằng ảnh A/B ở 3 cảnh (AC-02.4).
- Repo asset: `git.thuongh.xyz` (CE self-hosted, `glab` đã đăng nhập). Cách đóng gói **đã chốt: bundle + manifest + `SHA256SUMS`, không LFS** — LFS bắt mọi clone kéo đủ 2 GB và trả bandwidth cho thứ ta không dùng; asset gốc vẫn giữ trên máy dev vì instance không geo/HA.

### Q3 — Mức QC trước merge? → **ĐÃ CHỐT: chạy game thật là cổng chính, unit test sau**

- **Cổng chính:** golden path 12 mục (Phụ lục A) chạy trên bản build thật, có log + ảnh trong `artifacts/golden/`; chạy cuối **mỗi release** và trước mỗi merge lớn.
- **Cổng phụ:** CI `ParseCheckAll.gd` (`game/` + `ui/` + script gốc, đệ quy) + `TESTS PASSED: 1114 run, 0 failed` **khi push lên `main` hoặc mở PR**; không tin exit code, đọc stdout.
- `VerifyGame` (25 phút, cần GPU) chạy tay cuối mỗi phase, không đưa vào CI.

---

## 11. Quyết định kỹ thuật (Q-04/Q-05/Q-06 đã chốt 14/11/2026)

> **Đã đóng ở v2.2:** Q-01 (phạm vi) — người dùng chốt **"tất cả, đầy đủ"** 14/11. Q-03 (cổng QC) — chốt **"chạy game thật trước, unit test sau"**. Q-02 (ngưỡng mobile) — đang áp dụng mặc định, sẽ xác nhận bằng số đo thật ở W1.3.
>
> Q-04/Q-05/Q-06 (lấy từ `TECH-PLAN.md` §11, do @Architect nêu) **đã chốt 14/11/2026**: người dùng ủy quyền "quyết định kỹ thuật phải research rồi làm, không hỏi lại" — MausBot khóa theo mặc định đã kiểm chứng (nguồn tra 14/11/2026: Play Console Help, Android Developers, số liệu thị trường SAG/Counterpoint). Không còn câu nào mở.

### Q-04 — Thiết bị Android tham chiếu để đo? — **ĐÃ CHỐT 14/11/2026**

**Chốt:** **Xiaomi Redmi Note 11 (Snapdragon 680 / Adreno 610, 6 GB RAM, 1080p)** làm mốc QC chính — GPU yếu nhất trong dải SD 6xx/7xx, máy đó chạy được thì cả dải chạy được; **Samsung Galaxy A52 (Snapdragon 720G / Adreno 618)** làm mốc phụ. Galaxy A là họ máy tầm trung dẫn đầu thị trường, Redmi Note ngay phía sau (SAG/Counterpoint, tra 14/11/2026). Nếu không có sẵn đúng model, đo trên máy thật gần nhất trong dải SD 6xx/7xx mà người dùng đang có, ghi rõ model + GPU vào `docs/ASSET-OPT.md` **trước** khi đo APK/FPS, và dùng đúng máy đó cho mọi lần đo sau.

*Lý do khóa:* ngưỡng "không giảm chất lượng" và "FPS không giảm quá 5%" chỉ so sánh được nếu thiết bị cố định. Không có model, AC-02.6 không kiểm chứng được.

### Q-05 — Phát hành AAB hay APK? — **ĐÃ CHỐT 14/11/2026**

**Chốt:** **AAB cho store, APK cho QC**; ngưỡng **1,0 GB** tính trên **dung lượng người chơi tải về**. Không có lựa chọn khác cho store — Google Play **từ chối APK của app mới**, bắt buộc AAB từ 8/2021 (Play Console Help + Android Developers, tra 14/11/2026). Tách 2 preset ở W1: `Android Store` (AAB) + `Android QC` (APK); sửa cấu hình đang lệch: `export_presets.cfg` ghi `export_format="aab"` nhưng `export_path` là `...apk`.

*Lý do khóa:* hai định dạng cho hai con số khác nhau; AAB còn được Play split theo ABI/ngôn ngữ nên dung lượng tải về nhỏ hơn file build thô.

### Q-06 — Nếu sau tối ưu vẫn > 1,0 GB thì sao? — **ĐÃ CHỐT 14/11/2026**

**Chốt:** **chia pack theo vùng** (base + 3 vùng), tải phần đang chơi — thêm **~1 tuần** vào R1. Chỉ làm nếu số đo thật ở W1.3 vẫn vượt; không làm trước. Nếu phải chia: Play Asset Delivery cho từng pack tới **1,5 GB**, tổng on-demand tới **30 GB** (Play Console Help, tra 14/11/2026) — thừa sức cho mục tiêu 1,0 GB (Play đã cảnh báo dung lượng với người dùng từ >200 MB, nên 1,0 GB là lựa chọn sản phẩm, không phải giới hạn kỹ thuật).

*Lý do khóa:* quyết định **kiến trúc runtime** (streaming asset) đã chốt trước — W1.3 đo xong là triển khai hoặc bỏ ngay, không chờ duyệt lại.

### Ghi chú: 5 câu của @UI-Designer — PM đã tự quyết, không đưa lên người dùng

Đây là **lỗi parity/defect**, không phải lựa chọn phạm vi, nên tôi chốt luôn theo đề xuất của UI (đều nằm trong "ready for production"):

| Câu | Chốt | Nơi ghi |
|---|---|---|
| Sửa kích thước chạm ngay R1? | **Có** — 4 file HUD, không đổi `project.godot` | W1.8, AC-03B.5 |
| Thêm nút Nhảy + nút E? | **Có** — 88 px, chỉ hiện ở touch | AC-03B.2 |
| Hotbar 15 ô trên touch? | **15 đĩa quanh orb** như `7fb15be` (hoàn tác phương án A 15/11/2026 theo yêu cầu Thuong); cả 15 chiêu bấm được; bàn phím ẩn cả vòng | AC-03B.3 |
| Setting "Giảm chuyển động"? | **Không ở R1** — animation hiện ≤ 250 ms | OUT §5.7 |
| Ảnh chụp để đâu? | **Khối đầu tab Nhật ký**, tối đa 12 | AC-06.2, AC-10.2 |

---

## 12. Bàn giao

### 12.1 Tài liệu

| Tài liệu | Đường dẫn |
|---|---|
| PRD này | `D:\game\docs\PRD.md` |
| Spec gameplay gốc (5 trụ cột, kinh tế, hang, căn cứ) | `docs/superpowers/specs/2026-09-29-gameplay-design.md` |
| Spec bắn cung + súng sơn | `docs/superpowers/specs/2026-10-18-archery-paintball-design.md` |
| Spec nước thực | `docs/superpowers/specs/2026-10-24-realistic-water-design.md` |
| Bản đồ đợt 1 + trạng thái plan | `docs/superpowers/plans/2026-09-29-wave1-overview.md` |
| Hợp đồng service/state | `game/core/CONTRACTS.md` |
| Kế hoạch kỹ thuật (bàn giao @Architect) | `D:\game\docs\TECH-PLAN.md` |
| Thiết kế UI/UX (bàn giao @UI-Designer) | `D:\game\docs\UI-UX.md` (**849 dòng**) |
| Spec Album + Nhật ký chi tiết | `D:\game\docs\UI-ALBUM.md` (**910 dòng**) |
| Mockup HUD (mở bằng trình duyệt) | `D:\game\docs\mockups\ui-hud.html` |

### 12.2 Việc của từng bên (khi người dùng duyệt)

| Bên | Việc |
|---|---|
| **@Architect** | W1.2 (repo asset `git.thuongh.xyz`, bundle + manifest), W1.3 (pipeline tối ưu + chỉ số), W1.4 (CI + `ParseCheckAll.gd`), W1.5 (ranh giới tách `SceneRebuilder` + hạ `Transit.gd`), save v5/v6, kiến trúc C/D/E (Rules mới, `base.json`, `cave_rooms_2/3.json`, `GliderRules`/`BoatRules`/`GateRules`) |
| **@UI-Designer** | **W1.8** (HUD chạm: 4 file, ngưỡng 88 px, nút Nhảy + E, vòng chiêu touch đủ 15 đĩa quanh orb), Album **6 tab**, BasePanel, tủ trưng bày, HUD phương tiện (gió, nội lực, nút xuống), UI chạm cho 9 mini-game, màn hình lễ hội + tổng kết mùa |
| **@ProductSpec** | Giữ Phụ lục A (golden path), viết checklist nghiệm thu từng release, cập nhật PRD khi phạm vi đổi, kiểm số liệu trước mỗi release |

### 12.3 Trạng thái

**SPEC ĐÃ KHÉP — v2.14.** Đã phủ A→F, đã đối chiếu `TECH-PLAN.md` (v1.9), `UI-UX.md` (v1.3) + `UI-ALBUM.md`, và đối chiếu **code CI thật** theo review R1 của @Architect. **Không còn câu mở** — §11 đã đóng Q-04…Q-06 ngày 14/11/2026. R1 **đủ 17/17 bước có code**, đã gộp & push `main`: hạ tầng bước 1–10, 16, 17 + **W1.11–15 (Album data+rules, Album UI 6 tab, hook qua một cửa, Nhật ký, Save v5)** — `c832462` / `433cc0e` / `a542aa4` / `effba17` / `6d279ee` / `baff801`, cộng 2 commit UI album cuối ngày 15/11: `bf7f431` (`_ui_menu_active` coi Album là UI menu) + `7c8f239` (nút "Mở Album" trong Sổ tay), sau đó `98eaf9f` (fix diary F1 QA) + `550aa2f` (**port 20 test adversarial từ QA** → `min_tests.txt`/README **1.211**), rồi `b6ee501` (+2 test khóa grep guard → **1.213**), `16e7881` (**sửa gốc flake `test_story_soi`**), `88a7621` (**port 7 test `adv_guards` từ QA → `min_tests.txt`/README 1.220**), `2e45865` (docs PRD v2.12), `7fbf5ee` (firefly `BACK_SPRING` 5→12), `50b2d9b` (archery pin rng seed 2 — 3 flake đóng gốc, xem §12.4), `47e4789` (docs PRD v2.13), `330ce43` (**HUD AC-03B.4 — cụm nút đẩy 96 px = 48 dp khỏi cả hai cạnh**, xem AC-03B.4). CI GitHub chạy thật **28 lần** (20 xanh, 8 đỏ — mọi đỏ đã đóng): 3 run cuối đều xanh 5/5 — `50b2d9b` (run [43696945323](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43696945323)), `47e4789` (run [43697899730](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43697899730)), `330ce43` (run [43699285921](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43699285921)); cổng local tại `330ce43`: `TESTS PASSED: 1220 run, 0 failed, 0 skipped`. **Điều chỉnh phạm vi 15/11 (v2.12):** W2.9 "Chế độ chụp ảnh" (Should, US-10) chuyển sang R2 — R1 không còn tiêu chí nào treo (xem §12.3 v2.12). **Chưa export, chưa phát hành.**

**Sửa đổi v2.2 (so với v2.1):** quy ước đếm dòng (D8) · 6 tab Album thay vì 5 + ảnh rời (U1) · thêm W1.8 + US-03B cho HUD chạm (U2, U3) · 3 số đo tài liệu (D9, D10) · §11 gộp còn 3 câu mở và ghi rõ 5 câu của UI do PM tự quyết.

**Sửa đổi v2.3 (so với v2.2):** hai điểm do @Architect kiểm chứng bằng code, đã sửa **đồng bộ mọi chỗ xuất hiện** trong tài liệu (không chỉ dòng được nêu):
1. **AC-04.1 + S3 + phạm vi A + W1.5** — mốc tách `SceneRebuilder` đổi thành **≤ 3.000 dòng vật lý cuối R1, ≤ 1.500 LOC cuối R2** (mốc cũ "≤ 1.500 LOC trong R1" bất khả thi: S1–S5 chỉ chuyển 2.729 dòng vật lý).
2. **AC-03B.5/03B.6 + W1.8 + §1.9 U2 + §11 + §12.2 bàn giao** — phạm vi HUD chạm là **4 file**, thêm `game/HudRadialLayout.gd` (hằng số `BUTTON := 60.0` ở `:9`; sửa ở call-site sẽ lệch cả vòng chiêu).
3. **Đính chính trích dẫn:** rail 42 px nằm ở `game/ui/MapPanel.gd:36 const RAIL_BTN := 42.0`, **không phải** `GameHUD.gd:639` (dòng đó là `actions.custom_minimum_size.y` của hộp thoại cài đặt). Con số 42 đúng, chỗ trích sai.

**Sửa đổi v2.4 (so với v2.3) — đồng bộ với hành vi CI thật, không đổi ngữ nghĩa nghiệm thu.** Nguồn: review PR R1 của @Architect trên `chore/r1-ci` @ `82469ae` (chạy lại 5 job trên clone sạch, negative control 4/4). Bốn AC của US-03 đang mô tả **sai** việc code làm — người sau đọc AC sẽ "sửa code cho khớp" và phá thiết kế, nên sửa **chữ**, không sửa code:
1. **AC-03.1 + câu chuyện US-03 + Q3** — "mỗi push" → **push lên `main` và mọi PR** (`ci.yml:8–10`: `push: branches:[main]`). Push nhánh không PR thì không chạy.
2. **AC-03.2 + AC-04.2 + §1.8 C3** — phạm vi parse-check không phải "toàn bộ `game/` + `tools/` + `tests/`": `ParseCheckAll.gd` quét **`game/` + `ui/` + `*.gd` gốc**, và **cố ý bỏ** `tests/` (job `tests` lo) + `tools/` (tooling). Ghi thêm cổng `n < 276` và dòng tổng kết bắt buộc.
3. **AC-03.3 + AC-01.5** — "run < 1.114 → đỏ" → **`run + skipped = 1.114`**. Checkout không `assets/` cho 973 run + 141 skipped và vẫn xanh; chỉ suite biến mất mới đỏ.
4. **AC-03.4** — "xanh trên `81f76b6`" bất khả thi theo nghĩa đen (commit đó có trước CI; clone không asset luôn skip 141 test) → 5 job xanh trên **clone sạch của `82469ae`** ở **cả hai** điều kiện có/không `assets/`, verdict đọc stdout chứ không đọc exit code. (Lưu ý: đây là **chạy lại cục bộ trên clone sạch**, GitHub Actions chưa chạy thật vì chưa push.)
5. **AC-03.6** — "`assets/` lọt vào git" → **ngoài allowlist** (`assets/data/`, `assets/cave2/`, `assets/places.json`, `assets/world/*.json`), thêm ngưỡng 2.048 KB và cổng P7 của job `guards`.
6. **M5 + §1.1** — trạng thái cũ ("3 câu mở, chưa commit, HEAD `81f76b6`") → §11 đã đóng đủ, R1 bước 1–3 đã commit, HEAD `82469ae`, cây sạch.
7. **AC-01.1/01.4** — 1.384 → **1.429** file; 35,1 → **36,8 MB** (đo lại tại `82469ae`).
8. **AC-16.4** — không tồn tại ở tài liệu nào; chỉ là số bị nhảy, thêm ghi chú tại US-16, **không** đánh lại số AC.

**Sửa đổi v2.5 (so với v2.4) — chỉ dọn 6 dòng TRẠNG THÁI đã sai sau khi R1 đóng, không đổi ngữ nghĩa nghiệm thu.** Mốc: `main` @ `c9c9c0d` (đã push `origin/main`), CI chạy thật 4 lần.
1. **§1.1 nhánh/commit** — `main` @ `b37734d` + nhánh `chore/r1-ci` → **`main` @ `c9c9c0d`**, nhánh `chore/r1-ci` đã xoá sau merge `1d842ab`.
2. **§1.1 + R9 + W1.6** — `.git` "782 MB còn nợ `git gc`" → **34,4 MB**, `git gc --aggressive` đã chạy tại `538dff6`.
3. **R7** — "chưa merge nên `main` không có CI" → đã merge và **CI chạy thật trên GitHub** (1 đỏ có chủ đích, 3 xanh).
4. **AC-03.4** — chỉ đổi **chữ tham chiếu** "clone sạch của `chore/r1-ci` @ `82469ae`" → "clone sạch của commit `82469ae` (nhánh đã xoá)"; điều kiện nghiệm thu **không đổi**.
5. **§12.3** — "chưa push GitHub" → **đã push**; giữ nguyên "chưa export, chưa phát hành".
6. **Bảng đầu tài liệu** — mốc đo `f6cd9f6` → `c9c9c0d` (đo lại: 1.429 file / 36,8 MB, `.git` 34,4 MB, cây sạch).

**Sửa đổi v2.6 (so với v2.5) — chốt AC-03B.3, chỉ sửa chữ, không đổi code, không đổi AC nào khác.** Nguồn: review W1.8 của @Architect trên commit `3917324` (14/11/2026), đo rect thật headless; cập nhật cùng ngày sau khi `W1.8d` (`b873abc`) triển khai **phương án A**.
1. **AC-03B.3 chốt phương án A: touch hiện 5 đĩa chiêu quanh orb + nút "…" 88 px mở trang 9 chiêu còn lại; bàn phím ẩn cả vòng.** Bản cũ tự mâu thuẫn vì `CombatHUD.hotbar` (tên `RadialSkills`) **chính là** vòng chiêu — không có hàng 15 ô riêng để ẩn. Bản 15 đĩa 90 px phủ **26,1%** màn hình (490×490) và đè la bàn nhiệm vụ (`QuestHud` ở `y 295..333`), nên bị loại; A phủ **8,6%** (kèm nút "…" 11,5%) và không đè vùng nào. Cả 15 chiêu vẫn bấm được: 5 trên vòng + 9 trong trang + orb đánh thường.
2. **Đồng bộ mọi chỗ từng ghi "bỏ hotbar trên touch"** (không chỉ dòng AC): §1.9 U3, AC-03B.3, bảng chốt §11, W1.8 ở §5, bàn giao §12.2; `TECH-PLAN.md` W1.8 + W1.8d; `UI-UX.md` §1.9, §5.1, §5.3, §12.1 UI-4, Q-UI-3, §14.
3. **Trạng thái đo được tại `b873abc`** (`tools/MeasureHudDiscs.gd`, chạy lại được): 5 đĩa trên vòng + 9 đĩa trong trang + nút "…" đều **≥ 88 px (44 dp)**; orb 111,4 px (55,7 dp); cụm vòng **282×282** (8,6%), kèm nút "…" 282×377 (11,5%); hai mặt đĩa gần nhất cách **6,0 px**; trang 474×186 nằm trọn trong 1280×720; joystick **96 px (48 dp)** cả trái và đáy. → AC-03B.1 (phần số đo) và AC-03B.4 **đạt**. Phần "ảnh chụp trên máy Android 20:9 thật" của AC-03B.1 vẫn **mở**.

**Sửa đổi v2.7 (so với v2.6) — đồng bộ với đặc tả Album/Nhật ký R1 (`docs/R1-ALBUM-DIARY-SPEC.md`, 644 dòng, @ProductSpec). Không đổi phạm vi A→F, không đổi lịch release.** Chỉ sửa 4 AC đang **mâu thuẫn với code thật** — nếu giữ nguyên, người build sẽ "sửa code cho khớp AC" và tạo mục chết:
1. **AC-06.4 — tách nhóm tem khỏi luật id vật phẩm.** Câu cũ ("mọi id trong `items/materials/loot_tables`") làm tab Tem **không thể pass**: tem là tem dán sổ, không có trong `Items`/`materials`/loot. Nay: 4 tab vật phẩm giữ nguyên luật; tab `tem` kiểm theo **8 id cố định trong `AlbumRules.STAMPS`**.
2. **AC-06.2 — chốt ≥ 8 mục/nhóm (40 mục R1) và tab Tem = 8 tem cột mốc.** 6 tem mùa cần `season_close` (R3); nếu giữ, **5/6 mục không mở được trong R1** = mục chết. Tem mùa **dời R3**, không bỏ (tab Tem thành 14 khi R3 xong).
3. **AC-07.2/07.3 — "bắt côn trùng" → "nhìn thấy"; "nhận tem" → "dẫn xuất tem";** người ghi album là `AlbumActions.gd` với **2 handler** (`album_see`, `album_tem_sync`), không phải "handler" chung chung.
4. **AC-08.1/08.3 — nhật ký có bộ đệm ngày** (`profile/diary_day`, chọn theo `priority`) và giữ **đúng 30** dòng thay vì "tối thiểu 30". `TECH-PLAN.md` §6/§7 đã cập nhật cùng commit này (thêm `diary_note`, `album_tem_sync`, `profile/diary_day`; `diary_write` đổi thành rollover 6:00).

> **Việc còn phải làm ở tài liệu khác:** `UI-ALBUM.md` §5.7 còn ghi "Tab Tem (6 mục)" và câu "Sắp có: … tem mùa …" ở `:76` — **@UI-Designer** sửa cùng lúc với `AlbumPanel`; PRD không sửa hộ tài liệu UI.

**Sửa đổi v2.8 (so với v2.7) — hoàn tác AC-03B.3 về 15 đĩa (15/11/2026, yêu cầu trực tiếp của Thuong khi chơi thử `--touch-controls`).** Không phải quyết định của PM: người chơi chốt rằng giấu 9 chiêu sau nút "…" + trang là thao tác vô dụng trong combat, "đưa hub về như cũ". Code hoàn tác về bản 2 vòng cung 15 đĩa của `7fb15be` (commit riêng, xoá `HudMoreButton.gd`); các chỗ nêu "phương án A" ở §1.9 U3, §5 W1.8, AC-03B.3, bảng chốt §11, bàn giao §12.2 đã ghi rõ ghi chú hoàn tác. Đánh đổi được người chơi chấp nhận: cụm 490×490 = 26% canvas, Nhảy/E trong miệng cung.

**Sửa đổi v2.9 (so với v2.8) — đồng bộ trạng thái tài liệu với đĩa thật tại `main` @ `416e1bd` (15/11/2026); không đổi AC nào, không đổi phạm vi.** Header (phiên bản + trạng thái), §1.1 (nhánh/commit, file tracked, `.git`), R7 (số run CI), §12.3 và note trạng thái AC-03B.4 cập nhật theo HEAD thật; thêm §12.4 (nhật ký 3 lỗi 15/11). Lưu ý: các số đo `b873abc` trong mục v2.6 chỉ còn **giá trị lịch sử** — code đã hoàn tác về 15 đĩa; số đo hiện hành lấy từ `tools/MeasureHudDiscs.gd` (bản 15 đĩa). `TECH-PLAN.md` → v1.5, `UI-UX.md` → v1.1 cùng commit.

**Sửa đổi v2.10 (so với v2.9) — W1.11–15 đã có code thật: đồng bộ trạng thái + chốt 2 điểm lệch spec bằng chữ (giữ code, sửa chữ spec), không đổi phạm vi A→F, không đổi lịch release.** Mốc: `main` @ `7c8f239` (code HEAD lúc ghi; `baff801` là mốc CI xanh), đo 15/11:
1. **Trạng thái** — header, §1.1, R7, §12.3: R1 đủ 17/17 bước có code (W1.11 `c832462` album.json 40 mục + `AlbumRules` 17 event + `STAMPS` 8 + `album_see`/`album_tem_sync`; W1.12 `433cc0e` `AlbumPanel` 6 tab + nút Book HUD; W1.13 `a542aa4` hook 10 điểm chèn + 1 dẫn xuất qua một cửa `AlbumActions.note()` + guard; W1.14 `effba17` `diary.json` 9 mẫu + `diary_note`/`diary_write` + rollover 6:00 giữ đúng 30; W1.15 `6d279ee` `SaveGame` VERSION 5 + ma trận migration test; `baff801` `Enemy.gd` 1.499 dòng, dưới ngưỡng P7; cuối ngày thêm `bf7f431` + `7c8f239` — `_ui_menu_active()` coi Album là UI menu + nút "Mở Album" trong Sổ tay, giờ Album có **2 cửa vào**). Test `1.114` → **mốc cuối chuỗi W1.11–15** theo `min_tests.txt` (CI xác chứng 1.189 tại `baff801`, +2 test UI cuối ngày); cập nhật đồng bộ AC-01.5, AC-03.3, AC-05.2, S9, A4-giả định, câu cấm hồi quy và **README** (badge 1.189 → mốc mới ở `f11479d` — cổng docs của CI buộc khớp `min_tests.txt`). CI 16 run tới `baff801`: 10 xanh, 6 đỏ (1 chủ đích; 5 đỏ 15/11: flake `test_story_soi`, cổng README/min_tests lệch giữa chuỗi W1.12, cổng P7 `Enemy.gd` — **đều đã đóng ở `baff801`**).
2. **Chốt điểm lệch (a) — AC-06.4:** chỉ **3 tab sở hữu** (`ca`/`hoa`/`vat_pham_hang`) đối chiếu id với `Items.DATA` ∪ materials ∪ pages ∪ loot; tab `con_trung` là "nhìn thấy là ghi" — id không nằm trong `Items`/loot nên **không áp** kiểm sở hữu, đường mở kiểm bằng hook test. Code W1.11 (`AlbumRules.ITEM_TABS`) đã vậy từ đầu; chữ spec cũ "4 tab vật phẩm" sửa theo.
3. **Chốt điểm lệch (b) — AC-07.3:** guard cấm **ghi** path `profile/album/…` ngoài `AlbumActions` và cấm chuỗi `core.data["profile"]["album"]` ở mọi file; panel **đọc** qua `get_at` để hiển thị là **hợp lệ** (luật một cửa cấm ghi, không cấm đọc). Sửa chữ `R1-ALBUM-DIARY-SPEC.md` §2.4 hàng 2 (cũ: "chỉ `AlbumActions.gd` được chứa chuỗi `profile/album/`" — sai: guard cấm *lời gọi ghi*, không cấm *sự hiện diện của chuỗi đọc*).
`TECH-PLAN.md` → v1.6, `UI-UX.md` → v1.2 cùng commit.

**Sửa đổi v2.11 (so với v2.10) — đồng bộ số test + HEAD sau khi @SWE-Builder port 20 test adversarial từ QA về `main` (15/11/2026); không đổi AC nào, không đổi phạm vi A→F, không đổi lịch release.** Mốc: `main` @ `1e481cc`:
1. **Số test 1.213** (= mốc W1.11–15 + 20 test adversarial port từ QA ở `550aa2f`: `test_adv_save_v5.gd` 5 + `test_adv_album.gd` 9 + `test_adv_diary.gd` 6 + 2 test khóa grep guard ở `b6ee501`; `min_tests.txt` + README badge 1.213). Cập nhật đồng bộ: header, §1.1, bảng §1.2, S9, câu cấm hồi quy §5, AC-01.5, AC-03.3, AC-05.2, A4-giả định, §12.3.
2. **HEAD + CI:** HEAD đo `b6ee501` (= `origin/main`); đếm lại `func test_` = 1.213, file tracked 1.454; CI GitHub 22 run (14 xanh, 8 đỏ) — 3 run cuối 15/11: `550aa2f` **đỏ** do flake `test_story_soi` (run [43691118529](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43691118529)), `1e481cc` **xanh 5/5** (run [43691221019](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43691221019): 1070 run + 141 skipped = 1.211, 0 failed), `b6ee501` **xanh 5/5** (run [43692322110](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43692322110): 1072 run + 141 skipped = 1.213, 0 failed).
`TECH-PLAN.md` → v1.7 cùng commit. `UI-UX.md` giữ v1.2 (không đổi gì thuộc UI).

**Sửa đổi v2.12 (so với v2.11) — quyết định quản trị phạm vi (15/11/2026): W2.9 "Chế độ chụp ảnh" (Should, US-10) chính thức chuyển từ R1 sang R2. Không đổi số/nội dung AC nào, không đụng hạng mục khác, không đổi lịch release R1–R3.**
1. **Căn cứ:** §5.2 hàng W2.9 ghi sẵn quyền "Có thể cắt sang R2 nếu R1 căng"; 15/11 R1 còn 2 hạng mục Must đang chạy (W1.3 tối ưu asset, W1.5 tách file) — chốt cắt hạng mục Should duy nhất còn treo để R1 không còn tiêu chí nào treo.
2. **Sửa đồng bộ (7 chỗ):** header phiên bản, §1.4 hàng 13 (B → R2), §3.2 bảng khoảng trống (R1/B → R2), §5.2 W2.9 (đánh dấu đã chuyển), US-10 (đánh dấu chuyển R2; AC-10.1–10.4 giữ nguyên, thực hiện ở R2), Phụ lục A mục 7 (bỏ kỳ vọng ảnh khỏi cổng QC R1), §12.1 (SPEC ĐÃ KHÉP v2.12 + câu điều chỉnh phạm vi). `TECH-PLAN.md`/`UI-UX.md` không đổi trong commit này.
3. **Phạm vi R1 sau khi cắt:** Phase A (W1.1–W1.8) + Phase B (W2.1–W2.8) = 16 hạng mục WBS; R1 exit không còn phụ thuộc W2.9.

**Sửa đổi v2.13 (so với v2.12) — đồng bộ số test + HEAD sau chuỗi commit cuối ngày 15/11 (`16e7881` → `50b2d9b`): sửa gốc 3 flake + port 7 test `adv_guards`; không đổi AC nào, không đổi phạm vi A→F, không đổi lịch release.** Mốc: `main` @ `50b2d9b` (= `origin/main`), đo 15/11:
1. **Số test 1.213 → 1.220** = 1.213 + **7 test `adv_guards` port từ QA ở `88a7621`** (verdict c; `min_tests.txt` + README badge 1.220). Cập nhật đồng bộ: header, §1.1, bảng §1.2, S9, câu cấm hồi quy §5, AC-01.5 (1079 + 141), AC-03.3, AC-05.2, A4-giả định, §12.3. Các mốc lịch sử giữ nguyên (1.211 tại `550aa2f`, 1.213 tại `b6ee501`).
2. **HEAD + CI:** HEAD đo `50b2d9b`; đếm lại `func test_` = 1.220, file tracked 1.455; CI GitHub **26 run** (18 xanh, 8 đỏ — mọi đỏ đã đóng), 3 run mới cuối ngày đều xanh: `16e7881` (run [43693136371](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43693136371)), `88a7621` (run [43693714730](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43693714730)), `50b2d9b` **xanh 5/5** (run [43696945323](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43696945323)); cổng local tại `50b2d9b`: `TESTS PASSED: 1220 run, 0 failed, 0 skipped`.
3. **3 flake đóng gốc (xem §12.4):** `16e7881` sửa gốc `test_story_soi` (`move_and_slide` dùng engine physics delta, không phải `0.05` của `_tick`); `7fbf5ee` firefly `BACK_SPRING` 5→12; `50b2d9b` archery pin rng seed 2 (tất định). QA replay 600/600 xanh mỗi test.
`TECH-PLAN.md` → v1.8 cùng commit. `UI-UX.md` giữ v1.2 (không đổi gì thuộc UI).

**Sửa đổi v2.14 (so với v2.13) — đồng bộ sau `330ce43` (HUD AC-03B.4, 15/11/2026); không đổi ngữ nghĩa AC nào, không đổi phạm vi A→F, không đổi lịch release.** Mốc: `main` @ `330ce43` (= `origin/main`), đo 15/11:
1. **HEAD + CI:** HEAD đo `50b2d9b` → `330ce43` (chuỗi thêm `47e4789` docs v2.13 + `330ce43` HUD); CI **28 run** (20 xanh, 8 đỏ — mọi đỏ đã đóng), 3 run cuối xanh 5/5 (`50b2d9b`/`47e4789`/`330ce43` — run `43696945323`/`43697899730`/`43699285921`); test vẫn **1.220** (không thêm test; cổng local `330ce43`: 1220 run, 0 failed, 0 skipped).
2. **AC-03B.4 đạt** — số đo mới tại `330ce43` (`MeasureHudDiscs`): jump 96/200, interact 96/96, joystick 96 trái, nearest disc 6.4 px, failures 0; **không dùng lại số `b873abc` cũ**. Ghi rõ vì sao nâng vòng: `GAP` 24→96 làm cụm Nhảy/E đè vòng chiêu nên `CombatHUD` nâng `EDGE` 12→50 (dịch vòng 15 đĩa 38 px chéo), `ACTION_STEP` 110→104. **Rủi ro còn ghi rõ:** đĩa heal cách panel thẻ nhiệm vụ ~2,5 px (trước 50 px) — không chồng nhưng sát, phải theo dõi; không tuyên bố "không còn rủi ro".
3. **Sửa số stale:** AC-03B.6 còn ghi "1114 run" từ trước v2.10 → chuyển sang `min_tests.txt` (1.220, tại `330ce43`).
`TECH-PLAN.md` → v1.9 cùng commit. `UI-UX.md` không đụng trong commit này — @UI-Designer đồng bộ thành **v1.3** ở `55a43fb` (cùng chuỗi HUD AC-03B.4), tham chiếu phiên bản trong PRD cập nhật theo.

### 12.4 Nhật ký sửa lỗi 15/11/2026

3 lỗi người chơi báo khi chơi thử `--touch-controls`; 3 commit riêng đã push `main`; sau mọi commit test vẫn `1.114 run, 0 failed`. Mỗi lỗi có tool đo đứng (chạy lại được, kèm negative control) — nay là **cổng đứng** khi đụng HUD / NPC trên xe / scatter thực vật:

| # | Lỗi | Commit | Sửa gì | Tool đo — kết quả |
|---|---|---|---|---|
| 1 | HUD touch giấu 9 chiêu sau nút "…" + trang (hoàn tác phương án A) | `532dfc5` | về 15 đĩa 90 px 2 vòng cung như `7fb15be`; xoá `HudMoreButton.gd`; Nhảy/E về miệng cung | `tools/MeasureHudDiscs.gd` — 15 đĩa, nhỏ nhất 90 px (45 dp), `failures: 0` |
| 2 | Bánh xe xe đạp NPC lún ~10 cm dưới mặt đường vẽ | `df05802` | pose xe NPC lấy cao độ bề mặt vẽ (ray) thay cao độ terrain thô | `tools/CheckNpcBikes.gd` — PASS, 40 điểm đo, lệch tệ 0,000 m (negative control: mọi mẫu −0,09 m) |
| 3 | Cây/tre mọc giữa đường | `416e1bd` | flora kiểm tra hành lang đường (VillageNav + transit, +1 m) ở mọi điểm đặt; WorldFlora bỏ cây trên đường khi build | `tools/CheckFloraOnRoads.gd` — PASS, 0 cây trên hành lang (trước fix: 211) |

**Cùng ngày — 3 flake test đóng gốc** (điều tra QA, sửa gốc chứ không nới ngưỡng; sau khi đóng cổng full `1220 run, 0 failed`, QA replay 600/600 xanh mỗi test):

| # | Flake | Commit | Gốc lỗi | Verify |
|---|---|---|---|---|
| 4 | `test_story_soi` đỏ ngẫu nhiên (~0,4–0,7%/run) | `16e7881` | `move_and_slide` trượt theo **engine physics delta** (0.15/1-60/time_scale leak), không phải cố định `0.05` của `_tick`; tick-to-goal trần 12.000 bước, giữ nguyên ngưỡng 2.0/0.5/3.0 | run [43693136371](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43693136371) xanh |
| 5 | `test_cast` (đom đóm) kẹt vĩnh viễn ở BACK (~0,67%/run) | `7fbf5ee` | orbit spot di chuyển ~2,8 m/s, theo first-order rate k=5 để lại lag v/k ≈ 0,6 m > ngưỡng 0,45; nâng `BACK_SPRING` **5 → 12** (lag ~0,31), không đổi ngưỡng test | firefly 50 lượt **500/0** |
| 6 | `test_balloons_and_wind` đỏ ~0,44%/run | `50b2d9b` | balloon random có thể sinh trước mặt bia 20 m → arrow chạm bia trước, `arrow_hit` trả `kind=target` (đúng theo game); pin `rng.seed=2` trước `start(bong)`: mọi balloon cách bia ≥ 2,5 m, layout tất định 100% | archery 10 lượt **40/0**; run [43696945323](https://github.com/1bilstar/mua-he-nam-ay/actions/runs/43696945323) xanh 5/5 |


---

## Phụ lục A — Golden path 12 mục (cổng QC chính)

Chạy trên build thật, save mới, ~30 phút. Mỗi mục ghi **Đạt/Không** + ảnh chụp.

| # | Mục | Kỳ vọng |
|---|---|---|
| 1 | Vào game mới, tạo nhân vật | Vào được làng, không lỗi script |
| 2 | Nhập môn (Mẹ → trưởng thôn → bảng tin) | 4 bước xong, nhiệm vụ đầu tiên nhận được |
| 3 | Làm 1 việc bảng tin | Nhận thưởng xu, nhiệm vụ đánh dấu xong |
| 4 | Câu 1 con cá | Cá vào túi; nếu có B: toast album |
| 5 | Mở 1 hòm hang | Mini-game mở, giải được, nhận đồ |
| 6 | Ngủ 1 đêm ở nhà | Sang ngày mới, có tiền tiêu vặt, nhật ký (B) |
| 7 | Mở Album (B) | 6 tab, đúng số đã gặp (khối ảnh đầu tab Nhật ký là của R2 — W2.9 chuyển 15/11, §12.3 v2.12) |
| 8 | Mở Sổ tay (J) | 3 tab, nhiệm vụ đúng trạng thái |
| 9 | Đi xe đạp 100 m | Lên/xuống xe, không xuyên địa hình |
| 10 | Vào hang tầng 1 | Vào được, có trại, có hòm |
| 11 | Nói chuyện 1 NPC | Hội thoại mở/đóng, không kẹt |
| 12 | Lưu và load lại | Vị trí, xu, nhiệm vụ, album/base giữ nguyên |

**Mở rộng theo release:** R2 thêm "nâng cấp căn cứ + chế 1 món + mở hòm Quý + xuống hang tầng 2"; R3 thêm "thả diều + đi thuyền + dịch chuyển cổng + chơi 1 hoạt động lễ hội + xem tổng kết mùa".
