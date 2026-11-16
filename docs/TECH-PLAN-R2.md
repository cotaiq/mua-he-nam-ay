# TECH-PLAN R2 — "Thế giới sâu" — Kế hoạch kỹ thuật chi tiết

| | |
|---|---|
| **Phiên bản** | 1.0 — 2026-11-16 · @Architect |
| **Đầu vào** | `docs/PRD-R2.md` v1.0 (`5781926`) · `docs/TECH-PLAN.md` v1.9 §8.2, ADR-04/05/06/07/08, §9, §12 |
| **Baseline đo thật 16/11** | clone `D:\Dev\game-r2-arch` @ `5781926` (main `D:\game`, cây sạch) — xem §1 |
| **Ràng buộc** | Chỉ docs cho tài liệu này; code theo ADR-06 (Rules + Actions + Data + Scene + Test); P8: không đụng `gen_world.py`/`gen_transit.py`, ngoại lệ duy nhất `gen_secret_cave.py`; không merge/deploy bởi @Architect |

> Đơn vị dòng: **"dòng vật lý"** = tổng dòng file; **LOC** = dòng không trống (`Get-Content \| Where {$_ -match '\S'}`). P7 đo bằng **LOC**.

---

## 0. Tóm tắt

Ba mạch song song độc lập, 14 gói đúng PRD-R2 §4:

- **Mạch C (tuần 1–4):** G1 base lõi → G2 xưởng chế → G3 TreeHouse+UI → G4 tủ/giường/bản đồ → G5 bạn bè → G6 save v6.
- **Mạch D (tuần 5–10):** G7 puzzle 5 bậc (TRƯỚC mọi mini-game) → G8/G9 8 mini-game → G10 hòm Huyền thoại → G11 hang T2 → G12 hang T3 + bẫy → G13 săn kho báu lậu.
- **Mạch G14 (rải rác):** tách S6/S7 đưa `SceneRebuilder.gd` ≤ 1.500 LOC, không chặn mạch C/D.

Cổng chung mọi gói (PRD-R2 §10): **1 commit + `run_gate` xanh (parse + suite ≥ min_tests + boot smoke) + CI xanh khi push**.

---

## 1. Baseline — đo thật 16/11 @ `5781926` (clone riêng, chỉ đọc)

| Số liệu | Giá trị | Căn cứ |
|---|---|---|
| Test khoá | **1.246** (min_tests.txt; run + skipped = 1.246) | `.github/ci/min_tests.txt` |
| `SceneRebuilder.gd` | **2.960 dòng vật lý / 2.468 LOC** — P7 cần chuyển thêm **~968 LOC** | đo trực tiếp |
| `SaveGame.VERSION` | **5** (album + diary) | `game/SaveGame.gd` |
| `puzzles.json` | **4 kind** (`khoa_so`, `canh_nhip`, `chuong_da`, `noi_ong`) × **3 bậc** (`thuong`/`tot`/`hiem`) | đọc file |
| `chests.json` | **5 hòm** `c1..c5` (hang tầng 1) | đọc file |
| `resolved_tier` | `TIER_ORDER` đã đủ 5 bậc nhưng hàm **vẫn fallback hạ bậc** (`for t in TIER_ORDER`) — đúng bug ADR-08 | `game/core/PuzzleRules.gd` |
| Hang | `gen_secret_cave.py` hardcode floor 1 (`BOUNDS`, `LAYOUT=cave_rooms.json`, `SEED=19910`); `SecretCave.gd` `const META/BIN` floor1 | `tools/gen_secret_cave.py`, `game/cave2/SecretCave.gd:11` |
| State ghi được | `WRITABLE` prefix + `WRITABLE_EXACT` (`profile/diary`, `profile/diary_day`…) — **chưa có** `profile/base`, `profile/crafts` | `game/core/LocalService.gd:15,19` |
| Tài sản tái dùng | `SubdueRules.gd` + `EnemyMind.gd` (G13) · `Affinity.gd` + `game/story/Friends.gd` + `test_affinity.gd` (G5) · `tools/CapturePuzzles.gd`, `tools/verify/CheckCave.gd` | liệt kê file |
| VerifyGame | 12 domain preload, **không có `CheckGoldenPath`** | `VerifyGame.gd` |

**🔴 Nợ kỹ thuật phát hiện khi dựng kế hoạch:** ADR-09/R1-bước 16 ghi "golden path domain xong" nhưng **`CheckGoldenPath.gd` không tồn tại trong repo** (grep toàn repo = 0 file, không có trong preload của `VerifyGame.gd`). Không chặn gói nào của R2; xử ở §3-G14a. Cần @ProductSpec erratum TECH-PLAN §8.1 một khi G14a đóng.

---

## 2. Quyết định kiến trúc R2 (kèm phương án đã loại)

**AR1 — State schema mới (cho G6 save v6):**
- `profile/base = {level: int 0..5, built_day: int}` — object đơn, ghi **một lần mỗi lần nâng cấp**.
- `profile/crafts = {display: {slot_id: album_id}, made: {recipe_id: n}}` — display là tủ trưng bày (đọc Album, không sao chép dữ liệu), made là bộ đếm.
- Cả hai vào **`WRITABLE_EXACT`** (như `profile/diary`), vì mỗi đường là một object duy nhất; handler ghi bằng `Events.put`.
- *Đã loại:* nhét vào `profile/flags` (phẳng, mất cấu trúc 2 tầng — ADR-05 đã loại cho album, cùng lý do); prefix `profile/base/` (không có id con, prefix vô nghĩa).

**AR2 — Hợp đồng action mới (mọi handler thuần, errors + events ghi đủ vào `CONTRACTS.md` cùng commit):**

| Command | Gói | Errors | Events / kết quả |
|---|---|---|---|
| `base_upgrade {}` | G1 | `max_level`, `cannot_afford` (kèm `missing: [..]`) | spend xu + vật liệu, put `profile/base` |
| `base_craft {id}` | G2 | `bad_recipe`, `locked` (cấp < yêu cầu), `no_materials`, `bag_full` | spend nguyên liệu, grant vật phẩm, add `made` |
| `base_display {slot, album_id}` | G4 | `bad_slot`, `bad_album` (chưa gặp/id lạ), `same` | put `profile/crafts.display` |
| `legend_chain` (mở rộng `ChestActions`) | G10 | `bad_chest`, `opened`, `locked`, `mid_chain` | chuỗi 3 đề; sai → put `{step:1, locked_until}` (`apply:true`) |
| `cave_enter {floor}` / `cave_shortcut {id}` | G11 | `locked` (chưa mở stairs), `bad_floor` | đọc `CaveRules.can_descend(state)` |
| Ngủ ở căn cứ | G4 | — | **tái dùng đúng luồng ngủ hiện có** (xem AR6) |

- Params giả (`level:99`, `score:99999`) → bỏ qua/clamp, `ok:false`, state không đổi (AC-11.3, E2).
- Trói kẻ tranh hòm tái dùng event type `subdue` + `SubdueRules` sẵn có — **không** viết hệ chiến đấu mới (AR-PRD §5.3 W3.6: không vũ khí).

**AR3 — G7 một commit dữ liệu trước mini-game:** thêm bậc `quy`/`huyen_thoai` cho **4 kind hiện có** + **khai báo luôn 8 kind mới** (chỉ `id` + 5 bậc; Rules của chúng đến ở G8/G9), **cùng commit** sửa `resolved_tier` bỏ fallback (ADR-08). `_puzzle_problems()` kiểm: kind có đủ 5 bậc; kind bị `chests.json` tham chiếu **phải có Rules** (4 kind cũ). Kind khai báo sớm mà chưa có Rules không bị `chest_puzzle` chạm tới nên vô hại. *Đã loại:* thêm bậc sau từng mini-game (8 lần đỏ test — TECH-PLAN §8.2); khai báo kind mới từng đợt (trạng thái nửa vời, ADR-08).

**AR4 — G14/S6-S7 tách file:** số vùng dòng trong ADR-04 (file 5.605 dòng) **không còn đúng** — file nay 2.960 dòng. Bắt buộc quy trình: (1) đo lại bản đồ vùng bằng `grep -c` trước khi tách; (2) vùng > 40 tham chiếu chéo → **không tách**, ghi lại đây (E15); (3) ứng viên ưu tiên theo ADR-04 đính chính: mở rộng `SceneAssembly` (vùng assembly còn sót) và `InteractionRouter`/`PlayerRig` (vùng 2.322–2.959 của bản cũ). Mục đo được: **LOC ≤ 1.500** (từ 2.468). Luật diff chỉ-di-chuyển + shim 1 dòng, xoá shim khi `grep` = 0. G14 **không merge cùng ngày** với commit của G3/G4/G5/G11/G12/G13 chạm `SceneRebuilder` — rebase trước merge.

**AR5 — Hang tầng 2/3 (G11/G12):** mở rộng `gen_secret_cave.py` nhận `--floor 2|3`, đọc `cave_rooms_2.json`/`cave_rooms_3.json`, xuất `floor2/3_mesh.bin` + `_meta.json`; `SecretCave.gd` đổi `const META/BIN` → `@export var floor := 1` (ADR-06/D). Tầng nối bằng `anchors.stairs` + `CaveRules.can_descend(state)`; lối một chiều = corridor `one_way: true`; tường giả = wall `fake: true` + công tắc. **Bake idempotent + artifact commit** (P8 ngoại lệ duy nhất): thêm bước kiểm vào job CI `data` — chạy generator vào thư mục tạm, so hash `floorN_mesh.bin`/`_meta.json` với bản commit; lệch → đỏ (E14, ~10 giây). *Đã loại:* bộ dựng hang runtime procedural (mất `TerrainHole` + collision ổn định — ADR-06/D).

**AR6 — Giường căn cứ:** G4 mở đầu **bằng grep luồng ngủ hiện có** (`HomeActions`/`WorldActions`); giường chỉ gọi lại đúng handler/Rules đó + lưu + chuyển ngày, **không viết logic ngủ thứ hai** (AC-14.1 "như ngủ ở nhà", E5: không special-case lễ hội). Nếu luồng ngủ gắn cứng node nhà → raising thành 1 refactor nhỏ có test, ghi trong PR của G4.

**AR7 — VerifyGame:** thêm `tools/verify/CheckBase.gd` (tag `base`: 5 cấp, tủ, bạn ghé) ở G3; mở rộng `CheckCave.gd` cho tầng 2/3 ở G11/G12; mini-game dùng lại `tools/CapturePuzzles.gd` cho ảnh `[G]`. Không thêm domain mới nào khác — tránh phình VerifyGame.

---

## 3. WBS 14 gói — việc, file chạm, cổng, rủi ro

Ký hiệu cổng: **GATE** = run_gate xanh + min_tests bump đúng số test thêm + CI xanh; **[G]** = VerifyGame domain/capture + ảnh vào `artifacts/` (không commit PNG).

### Mạch C — Căn cứ (tuần 1–4)

| # | Gói | File chạm chính | Phụ thuộc | Test mới (ước) | Cổng riêng | Rủi ro + cách đo |
|---|---|---|---|---|---|---|
| **G1** | `base.json` + `BaseRules` + `BaseActions` (`base_upgrade`) + `_base_problems` + CONTRACTS | `game/core/BaseRules.gd`, `game/core/actions/BaseActions.gd`, `assets/data/base.json`, `LocalService.gd` (register), `DataStore.gd`, `CONTRACTS.md` | R1 | ~10 (T1 determinism/bên/rác + T2 happy + từng mã lỗi + atomic + params giả) | AC-11.3/11.4/11.6/**11.7** · GATE · min_tests → ~1.256 | Giá 5 cấp là số phát hành — `BaseRules.cost(n)` phải khớp `base.json` từng cấp (test đối chiếu, không hardcode) |
| **G2** | `crafts.json` + `CraftRules` + `base_craft` + `_crafts_problems` | `CraftRules.gd`, `BaseActions.gd` (+1 handler), `assets/data/crafts.json`, `DataStore.gd` | G1 | ~12 (thêm test **vật liệu chết** AC-12.4: cả 6 id `materials.json` xuất hiện ≥1 công thức; recipe hỏng bị `problems()` báo) | AC-12.3/12.4/12.5 · GATE · T3 | Nguyên liệu id lấy từ `materials.json` — id gõ sai phải đỏ ở `test_data.gd`, không phải lúc chơi |
| **G3** | `TreeHouse.gd` 5 cấp + `BasePanel.gd` (bàn giao UI @UI-Designer) | `game/life/base/TreeHouse.gd`, `game/ui/BasePanel.gd`, `SceneRebuilder.gd` (hook spawn) | G1 | ~8 (panel logic + hook) | AC-11.1/11.2/11.5 · `[G]` CheckBase · GATE | Chạm `SceneRebuilder` — commit hook tách riêng, không trộn với G14 |
| **G4** | Tủ trưng bày + giường + bản đồ kho báu | `BaseActions.gd` (+`base_display`), `AlbumRules.gd` (chỉ đọc), `BasePanel.gd`; **điểm kho báu ghi trong `base.json`** (`treasure_spots` 3 điểm — không lập bảng dữ liệu thứ 6) | G3 | ~8 | AC-13.x, AC-14.x · `[G]` · GATE | AR6: grep luồng ngủ trước; tủ **đọc Album** — không sao chép dữ liệu (AC-13.3, E4: album rỗng/mục bị xoá → giữ mục cũ) |
| **G5** | Bạn bè ghé chơi | `game/story/Friends.gd`, `game/life/npc/Affinity.gd` (tái dùng), lịch ghé = `daily/counters/visit_<id>` | G3 | ~8 | AC-15.x · `[G]` · GATE | Bạn kẹt hình khối căn cứ (E1, AC-15.4) — thêm 1 test spawn/leave, đổi cấp giữa lúc ghé không văng người chơi |
| **G6** | **Save v6** + migration ma trận M1–M7 | `game/SaveGame.gd` (VERSION 6, `_migrate_v6`), `LocalService.gd` (WRITABLE_EXACT += `profile/base`, `profile/crafts`), `tests/core/test_save_migration.gd`, `test_save_v6.gd` | **G1, G2** (bump sau khi state thật tồn tại — 1 lần duy nhất trong R2, ADR-05) | ~14 (M1–M7 + round-trip + thiếu khoá + sai kiểu + file hỏng) | AC-16.1/16.2/16.3 · GATE · ma trận xanh | K7: người chơi thật — `.bak` trước ghi; M2 so **từng khoá** với M1; test đường v5→v6 bắt buộc (người R1 lên R3 đi v5→v6→v7) |

### Mạch D — Hang sâu + mini-game (tuần 5–10)

| # | Gói | File chạm chính | Phụ thuộc | Test mới (ước) | Cổng riêng | Rủi ro + cách đo |
|---|---|---|---|---|---|---|
| **G7** | **W4.1:** `puzzles.json` 5 bậc cả 12 kind + sửa `resolved_tier` (AR3, 1 commit) | `assets/data/puzzles.json`, `PuzzleRules.gd`, `ChestActions.gd` (`no_tier`), `_puzzle_problems` | R1 | ~6 (quý đúng bậc, bậm lạ `""`+error, `no_tier`, determinism 3 bậc cũ **không đổi**) | AC-17.4/17.5 · GATE — **làm TRƯỚC G8–G10** | Đỏ suite cũ nếu đổi tham số 3 bậc cũ — test determinism seed cũ là hàng rào |
| **G8** | Mini-game đợt 1 (4 kind: ghép tranh trượt, mê cung bi, cân đĩa đá, dân gian/ghép chữ) | `game/core/puzzles/<kind>_rules.gd` ×4, `game/puzzle/scenes/*.gd` ×4, `tools/CapturePuzzles.gd` | G7 | ~80–100 (mỗi kind ~20–25: determinism + biên + input rác + UI smoke) | AC-17.1→17.3, 17.6 · `[G]` capture · GATE | K5 nhàm: mỗi kind 1 cơ chế khác (kéo/xoay/cân/xếp) — đối chiếu bảng cơ chế trong PR trước khi làm kind thứ 2 |
| **G9** | Mini-game đợt 2 (gương dẫn sáng, Tháp Hà Nội, ô ăn quan, Sokoban) | như G8 ×4 | G8 | ~80–100 | như G8 | Như G8; đóng khoá 60s dùng `GameClock` + state (E7: không reset bằng restart) |
| **G10** | Hòm Huyền thoại (chuỗi 3, giới hạn giờ) | `ChestActions.gd` (`legend_chain`), `chests.json` (+1 hòm tier `huyen_thoai` tầng 3), state `profile/flags/legend` | G9 | ~8 (chuỗi đúng/sai giữa chừng, reset E10, thưởng đúng bậc AC-18.3) | AC-18.x · GATE | Thưởng luôn Huyền thoại — test đọc tier từ **phản hồi service**, không đọc UI (AC-17.6 pattern) |
| **G11** | Hang tầng 2: `gen_secret_cave.py --floor 2`, 8–10 phòng, trại, tường giả, 5 hòm T→Q | `tools/gen_secret_cave.py`, `assets/data/cave_rooms_2.json`, `game/cave2/SecretCave.gd` (`@export var floor`), `CaveRules.gd`, `CaveActions.gd`, `DataStore.gd` (`_cave_problems`), `CheckCave.gd` | G7 | ~30–40 (cave rules, connectivity — không phòng chồng, mọi phòng nối từ lối vào AC-19.5; idempotent bake E14/AC-19.7) | AC-19.x · `[G]` · GATE + CI hash bake | Bake lệch → CI đỏ ngay (AR5); kích thước mesh mới đo get-size ≤ 1,0 GB |
| **G12** | Hang tầng 3 + 2 bẫy (sàn sập, khí ngủ) + đá khắc | `--floor 3`, `cave_rooms_3.json`, `TrapRules.gd` (6 loại), `traps.json`, `_trap_problems`, `CheckCave.gd` | G11 | ~30–40 (mỗi bẫy: kích hoạt + cooldown + không chết/kẹt E11/E12; ngất về trại AC-20.5) | AC-20.x · `[G]` · GATE | Bẫy không giết người chơi — test ngập/kẹt hình học bắt buộc trước khi gọi xong |
| **G13** | Săn kho báu lậu (kẻ tranh hòm) | tái dùng `EnemyMind.gd`, `SubdueRules.gd`; spawn trong `cave_rooms_2/3.json`; thưởng qua quest/huy hiệu | G11 | ~15–20 (trói, tỉnh bỏ chạy, không kẹt vĩnh viễn AC-21.3/E13, công an áp giải) | AC-21.x · `[G]` · GATE | AI kẹt hình học — chạy `VerifyGame --only=cave` + test di chuyển; không máu, không vũ khí (AR2) |

### Mạch G14 — Tách file (rải, không chặn)

| # | Gói | Việc | Phụ thuộc | Cổng | Rủi ro |
|---|---|---|---|---|---|
| **G14** | S6/S7 tách `SceneRebuilder.gd` ≤ 1.500 LOC | theo AR4: đo bản đồ vùng → tách từng bước 1 commit chỉ-di-chuyển + shim → xoá shim khi grep=0 | song song; **không merge cùng ngày** với commit G3/G4/G5/G11/G12/G13 chạm `SceneRebuilder` | P7: **LOC ≤ 1.500** (đo cuối R2) · GATE mỗi bước · boot smoke | K1: mỗi bước là cơ hội đỏ 1.246 test — golden/cave check sau mỗi bước; vùng > 40 tham chiếu chéo → không tách (E15) |
| **G14a** | Nợ R1: tạo `tools/verify/CheckGoldenPath.gd` (ADR-09) — file **không tồn tại** dù §8.1 ghi xong | độc lập, nhỏ (1 domain 12 bước Phụ lục A) | tag `golden`, chạy được `VerifyGame --only=golden`; @ProductSpec erratum §8.1 sau đó | Cổng release R2 chạy golden trước khi chốt |

**Test tổng ước tính:** C ≈ +60, D ≈ +250–300 (khớp dải TECH-PLAN §9.3), G6 ≈ +14 → cuối R2 ≈ **1.570–1.620**. min_tests.txt bump **đúng số test mỗi commit**, không dồn cuối tuần. CI vượt 10 phút → tăng shard 4→6 trước khi cắt test (K8).

---

## 4. Cổng nghiệm thu R2 (Definition of Done — khớp PRD-R2 §10)

| Cổng | Điều kiện | Ai đo |
|---|---|---|
| Mỗi gói | GATE (parse + suite ≥ min_tests + boot smoke) + CI xanh | SWE chạy, PM/QA đối chiếu |
| T3 Data | `problems() == []` với 5 bảng mới: `base`, `crafts`, `puzzles` (5 bậc), `cave_rooms_2/3`, `traps` | CI job `data` |
| P7 | `SceneRebuilder.gd` LOC ≤ 1.500 cuối R2 | lệnh đo §0, ghi vào PR đóng R2 |
| Save | M1–M7 xanh + `.bak` | test suite |
| Bake hang | CI hash `floorN_mesh.bin`/`_meta.json` khớp generator (G11 trở đi) | CI job `data` |
| Golden `[G]` | ảnh/log mọi AC `[G]` US-11→21 trong `artifacts/` + `CheckGoldenPath` chạy được (G14a) | QA/SWE |
| Kinh tế | AC-12.4 không vật liệu chết; **không đổi giá/trần đã phát hành** | test + review Architect |
| Release | boot smoke + FPS ≥ 95% baseline máy tham chiếu + get-size AAB ≤ 1,0 GB | DevOps-SRE |

---

## 5. Rủi ro tổng hợp (Riêng từng gói nằm ở §3)

| # | Rủi ro | Dấu hiệu sớm | Giảm thiểu | Rollback |
|---|---|---|---|---|
| R2-1 | S6/S7 hồi quy ngầm (K1) | test xanh nhưng boot/golden fail | 1 commit/bước, shim, boot smoke mỗi bước | revert commit đó |
| R2-2 | Suite cũ đỏ khi G7 đổi tier | determinism test 3 bậc cũ đỏ | không đổi tham số 3 bậc cũ (ADR-08); G7 trước mini-game | revert G7 |
| R2-3 | Save v6 hỏng save thật (K7) | migration đỏ | ma trận M1–M7, `.bak`, không đổi nghĩa khoá cũ | hotfix đọc cả v5/v6 |
| R2-4 | Asset phình do mesh hang mới | get-size > 1,0 GB sau G11/G12 | đo get-size sau mỗi tầng; mesh bake nén như floor1 (~906 KB) | giảm phòng/nội suy lại |
| R2-5 | Kẻ tranh hòm kẹt hình học | test di chuyển đỏ | test kẹt bắt buộc trước khi đóng G13 | tắt spawn bằng cờ trong data |
| R2-6 | Mini-game trùng cơ chế (K5) | review bảng cơ chế | mỗi kind 1 cơ chế; playtest sau G8 | cắt kind, không thêm bù |
| R2-7 | Phình phạm vi (K10) | PR thêm ngoài PRD-R2 §3 | OUT-list chốt; mọi thêm phải sửa PRD trước | trả PR |

---

## 6. Thứ tự thực thi 10 tuần & bàn giao

| Tuần | Gói | Ghi chú merge |
|---|---|---|
| 1 | G1 → G2 (bắt đầu) | G14 đo bản đồ vùng (chỉ đo, chưa tách) |
| 2 | G2 xong → G3 | — |
| 3 | G4 → G5 | — |
| 4 | **G6 save v6** — chốt nửa C | G14 bước đầu nếu C yên tĩnh |
| 5 | **G7** (1 commit dữ liệu + resolved_tier) | G14a CheckGoldenPath |
| 6–7 | G8 → G9 | — |
| 8 | G10 → G11 | G14 nốt bước còn lại |
| 9 | G12 → G13 | — |
| 10 | Cổng R2 §4 + đo P7 + get-size + golden | **đóng R2** |

| Bên | Việc tiếp theo |
|---|---|
| **@SWE-Builder** | Làm tuần 1: G1 theo đúng AR2/§3-G1; PR đến @Architect review từng gói trước merge |
| **@UI-Designer** | BasePanel/tủ/bản đồ + mini-game touch theo `UI-UX.md`, song song G3 |
| **@ProductSpec** | Erratum TECH-PLAN §8.1 (bước 16 golden path) sau khi G14a đóng; giữ PRD-R2 chốt scope |
| **@QA-Sentinel** | Đối chiếu cổng từng gói (evidence vào `artifacts/`), nhất là M1–M7 và `[G]` hang |
| **@DevOps-SRE** | Job CI hash bake (G11), đo get-size + FPS release |

---

## 7. Nhật ký phiên bản

| Bản | Ngày | Sửa gì | Vì sao |
|---|---|---|---|
| v1.0 | 2026-11-16 | Bản đầu: WBS 14 gói + cổng + rủi ro, AR1–AR7, phát hiện nợ `CheckGoldenPath` (G14a) | Yêu cầu PM 16/11; mọi số liệu baseline đo trên clone @ `5781926` |
