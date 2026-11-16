# PRD R2 — "Thế giới sâu" (Căn cứ bí mật + Hang tầng 2–3)

| | |
|---|---|
| **Phiên bản** | 1.0 — 2026-11-16 |
| **Trạng thái** | Phạm vi đã duyệt mở R2 (Sếp, 16/11 sáng); tài liệu này chốt **gói việc + cổng nghiệm thu từng gói** |
| **Tác giả** | @ProductSpec |
| **Nguồn tham chiếu** | `docs/PRD.md` §5.3–5.4, §6 US-11→US-21 · `docs/TECH-PLAN.md` v1.9 §8.2, ADR-04/05/06/07/08 · hiện trạng repo đo ngày 16/11: main @ `ca6d0f7`, 1.246 test xanh, `SaveGame.VERSION = 5`, `SceneRebuilder.gd` 2.960 dòng vật lý |
| **Ràng buộc tuyệt đối** | Chỉ docs trong `docs/` cho tài liệu này; code theo ADR-06 (Rules + Actions + Data + Scene + Test); không đụng pipeline bake thế giới (P8, ngoại lệ duy nhất `gen_secret_cave.py`); không thay đổi cân bằng kinh tế đã phát hành |

> Quy ước kiểm chứng AC giữ nguyên PRD.md: `[G]` chạy game thật, `[T]` test headless, `[M]` đo/đếm bằng lệnh.

---

## 0. Tóm tắt

R2 biến hai "vòng lặp bị đứt" lớn của R1 thành vòng kín: **vật liệu → căn cứ/xưởng chế** (Phase C, 4 tuần) và **hòm/mini-game → hang sâu 3 tầng** (Phase D, 6 tuần). Kèm 2 gói nền: **save v6** (ADR-05) và **vòng tách S6/S7** đưa `SceneRebuilder.gd` về ≤ 1.500 LOC (ADR-04/P7). Tổng 10 tuần, 14 gói, mỗi gói 1 commit + cổng xanh.

## 1. Vấn đề & mục tiêu

**Vấn đề** (PRD.md §1.5): nhặt được 6 loại vật liệu (`tre`, `go`, `day_thung`, `sat_vun`, `da_mau`, `ngoc_hang`) nhưng chẳng tiêu vào đâu; hang tầng 1 chỉ 7 phòng rồi hết; hòm chỉ 4 cơ chế lặp lại ở 3 bậc.

**Mục tiêu R2:**

- ✅ Mỗi loại vật liệu có ≥ 1 công thức tiêu (AC-12.4) — hết "vật liệu chết".
- ✅ Căn cứ 5 cấp có lý do tiêu xu + vật liệu, mở dần: xưởng chế (cấp 2) → tủ + giường (cấp 3) → bản đồ kho báu (cấp 4).
- ✅ Hang 3 tầng, 8 mini-game mới × 5 bậc, hòm Huyền thoại, 2 bẫy mới, kẻ tranh hòm — chỗ tiêu nội lực/ná và chỗ nhận phần thưởng xứng công.
- ✅ Save v6 an toàn cho người chơi cũ (v4, v5) — migration có ma trận test.

## 2. Người dùng mục tiêu & tiêu chí thành công

Persona giữ nguyên PRD.md §2.2 (người chơi ghép mảnh đời sống, người mê sưu tầm, người chơi mobile ngắn session).

| Tiêu chí | Ngưỡng |
|---|---|
| Vòng vật liệu kín | 6/6 loại có ≥ 1 lệnh chi (test kinh tế) |
| Giữ người chơi cũ | Save v4/v5 mở R2: nguyên vẹn cấp, xu, album, nhiệm vụ (AC-16.3) |
| Chiều sâu nội dung | Hang 3 tầng ≈ 24–30 phòng, 12 cơ chế mini-game × 5 bậc |
| Chất lượng | 0 test đỏ trong suite hiện có (≥ 1.246) sau mỗi gói; CI 5 job xanh |

## 3. Phạm vi IN / OUT

**IN** — đúng PRD.md §5.3 + §5.4: W3.1–W3.9 (căn cứ), W4.1–W4.8 (hang + mini-game), save v6, vòng tách S6/S7 (ADR-04), mở rộng `DataStore.problems()` cho 5 bảng mới (ADR-07), sửa `resolved_tier` (ADR-08).

**OUT** — mọi thứ của R3: `vehicles.json`/`VehicleHost`, diều/thuyền/cân đẩu vân/cổng, `festival.json`, chợ tem, tổng kết mùa, **save v7** (AC-16.5 giữ nguyên, làm ở R3). OUT chung giữ PRD.md §5.7: không chơi mạng, không đụng `gen_world.py`/`gen_transit.py`, không vũ khí/bí kíp mới, không đổi giá đã phát hành.

## 4. Bản đồ gói việc + cổng nghiệm thu

Thứ tự và phụ thuộc theo TECH-PLAN §8.2; cổng chung mọi gói: **1 commit + `run_gate` xanh (parse + full suite ≥ 1.246/0 + boot smoke) + CI xanh khi push**.

| # | Gói | Việc chính | Phụ thuộc | Cổng nghiệm thu riêng |
|---|---|---|---|---|
| 1 | Base lõi | `base.json` + `BaseRules` + `BaseActions` (`base_upgrade`) | R1 | AC-11.3/11.4/11.6/11.7 · T1+T2 xanh |
| 2 | Xưởng chế | `crafts.json` + `CraftRules` + `base_craft` | 1 | AC-12.3/12.4/12.5 · T1+T2+T3 |
| 3 | TreeHouse + UI | `TreeHouse.gd` 5 cấp + `BasePanel.gd` | 1 | AC-11.1/11.2/11.5 · `[G]` golden |
| 4 | Tủ + giường + bản đồ | `base_display`, ngủ, bản đồ kho báu | 3 | AC-13.x, AC-14.x |
| 5 | Bạn bè ghé chơi | lịch ghé + thoại + Affinity trần ngày | 3 | AC-15.x |
| 6 | Save v6 | `VERSION = 6` + migration theo ma trận §6 | 1, 2 | AC-16.1/16.2/16.3 · ma trận test |
| 7 | **W4.1 puzzle 5 bậc** | `puzzles.json` 5 bậc cả 12 kind + sửa `resolved_tier` | R1 | AC-17.4/17.5 · **làm trước mọi mini-game** |
| 8 | Mini-game đợt 1 | ghép tranh trượt, mê cung bi, cân đĩa đá, dân gian/ghép chữ | 7 | AC-17.1→17.3, 17.6 |
| 9 | Mini-game đợt 2 | gương dẫn sáng, Tháp Hà Nội, ô ăn quan, Sokoban | 8 | như gói 8 |
| 10 | Hòm Huyền thoại | chuỗi 3 mini-game giới hạn giờ | 9 | AC-18.x |
| 11 | Hang tầng 2 | `gen_secret_cave.py --floor 2`, 8–10 phòng, trại, tường giả | 7 | AC-19.x |
| 12 | Hang tầng 3 + 2 bẫy | `--floor 3`, hòm Huyền thoại, đá khắc; sàn sập + khí ngủ | 11 | AC-20.x |
| 13 | Săn kho báu lậu | kẻ tranh hòm, `SubdueRules`, công an áp giải | 11 | AC-21.x |
| 14 | **S6/S7 tách file** | chuyển ~1.000 dòng vật lý còn lại của `SceneRebuilder.gd` (ADR-04) | song song, không chặn 1–13 | P7: ≤ **1.500 LOC** cuối R2 · luật diff chỉ-di chuyển |

**Vì sao gói 7 trước gói 8–10:** làm 8 mini-game trước rồi mới sửa tier phải sửa lại 8 bộ test + 8 cảnh; làm trước là 1 commit + 1 test (TECH-PLAN §8.2).

**Gói 6 đúng vị trí:** save v6 chỉ bump sau khi `base`/`crafts` có state thật (gói 1, 2) — tránh bump hai lần trong R2.

## 5. User Stories & Acceptance Criteria

Số US/AC giữ nguyên `PRD.md` §6 (không đánh lại để không phá tham chiếu chéo); mỗi story nêu thêm test tầng và edge case. AC **mới** (chỉ có ở tài liệu này) đánh dấu **[mới]**.

### US-11 — Căn cứ 5 cấp (P1, Must)
*Là người chơi, tôi muốn một căn cứ của riêng mình để tiêu xu và vật liệu có ý nghĩa.*

- **AC-11.1** `[G]` Cấp 1 mua 200 xu + vật liệu theo `base.json`; UI xác nhận trước khi trừ.
- **AC-11.2** `[G]` 5 cấp đúng giá **200 / 600 / 1.500 / 3.500 / 8.000 xu**; mỗi cấp đổi hình khối nhìn thấy được.
- **AC-11.3** `[T]` Thiếu xu/vật liệu → `ok:false`, không trừ gì (atomic).
- **AC-11.4** `[T]` Nâng ở cấp 5 → `ok:false, error:"max_level"`.
- **AC-11.5** `[G]` `profile/base = {level, built_day}`; load lại save đúng cấp.
- **AC-11.6** `[T]` `BaseRules.cost(n)` khớp `base.json`, đủ 5 cấp.
- **AC-11.7** `[Mới]` `[T]` `base.json` qua `DataStore.problems()`: id vật liệu tồn tại, giá > 0, cấp 1..5, không id trùng, không khoá lạ (ADR-07); `test_data.gd` đỏ nếu `problems() != []`.

Test: T1 `test_base_rules` (determinism + biên + input rác), T2 `test_base_actions` (happy + từng mã lỗi + atomic + `params giả` như `level:99`).

### US-12 — Xưởng chế (P1, Must)
- **AC-12.1** `[G]` Cấp ≥ 2 mở xưởng; thấp hơn → panel báo "cần nâng cấp".
- **AC-12.2** `[G]` Chế ≥ 6 món từ `crafts.json`; mỗi món hiện công thức + số lượng đang có.
- **AC-12.3** `[T]` Đủ nguyên liệu → trừ đúng, thêm đúng; thiếu → `ok:false`, không trừ.
- **AC-12.4** `[M]` Không còn vật liệu chết: cả 6 loại (`tre`, `go`, `day_thung`, `sat_vun`, `da_mau`, `ngoc_hang`) đều được ≥ 1 công thức dùng; test đối chiếu.
- **AC-12.5** `[T]` Công thức trỏ nguyên liệu không tồn tại → `problems()` báo, panel bỏ qua món đó (không crash).

Test: T1 `test_crafts`, T2 trong `test_base_actions` (`base_craft`), T3 `test_data`.
Ràng buộc: không chế vũ khí mạnh — chỉ trang trí, dụng cụ, đồ ăn (PRD.md §5.3 W3.6).

### US-13 — Tủ trưng bày (P2, Should)
- **AC-13.1** `[G]` Cấp ≥ 3 mở tủ; chọn 1 mục Album để trưng bày.
- **AC-13.2** `[G]` Tủ hiện đúng hình + tên; đổi mục đổi ngay.
- **AC-13.3** `[T]` Chọn mục chưa gặp/id lạ → `ok:false`, giữ mục cũ.
- **AC-13.4** `[G]` Album rỗng → ô trống có gợi ý, không crash.

Kiến trúc: `base_display` **đọc Album** qua `AlbumRules`, không lưu bản sao dữ liệu (ADR-06/C).

### US-14 — Giường + bản đồ kho báu (P2, Should)
- **AC-14.1** `[G]` Ngủ ở căn cứ: hồi thể lực, lưu game, chuyển ngày như ngủ ở nhà.
- **AC-14.2** `[G]` Bản đồ (cấp ≥ 4) đánh dấu **3** điểm kho báu chưa mở; mở rồi dấu biến mất.
- **AC-14.3** `[T]` Không lộ điểm đã mở; không quá 3 điểm cùng lúc.

### US-15 — Bạn bè ghé chơi (P2, Should)
- **AC-15.1** `[G]` Cấp ≥ 2: mỗi ngày 1/3 bạn ghé theo lịch (chiều/tối), thoại riêng.
- **AC-15.2** `[G]` Nói chuyện → +Affinity, trần 1 lần/ngày/bạn.
- **AC-15.3** `[T]` Gọi 2 lần cùng ngày → lần 2 không cộng.
- **AC-15.4** `[G]` Bạn không kẹt trong hình khối căn cứ; rời đi đúng giờ.

### US-16 — Save v6 (P1, Must)
- **AC-16.1** `[T]` `SaveGame.VERSION = 6`; v4→v6 và v5→v6 đều migrate đúng.
- **AC-16.2** `[T]` Round-trip v6; thiếu khoá `base`/`crafts` → bù mặc định, không crash.
- **AC-16.3** `[G]` Người chơi cũ sau cập nhật: cấp, xu, vật phẩm, album, nhiệm vụ nguyên vẹn.
- *(AC-16.5 = save v7, thuộc R3 — ngoài phạm vi R2. Dãy số nhảy 16.3→16.5 là có chủ đích, không đánh lại.)*

Chi tiết ma trận test: §6 dưới.

### US-17 — 8 mini-game mới + 5 bậc (P2, Must)
- **AC-17.1** `[T]` Mỗi kind: `Rules.generate/verify` thuần; cùng seed → cùng đề; verify đúng/sai chính xác.
- **AC-17.2** `[G]` Chơi được bằng chuột + bàn phím **và** chạm; không cần phím tắt riêng.
- **AC-17.3** `[G]` Giải sai → hòm khoá 60 giây + **đổi đề** lần sau.
- **AC-17.4** `[T]` `puzzles.json` đủ 5 bậc cho cả 12 kind; `problems()` rỗng.
- **AC-17.5** `[T]` `resolved_tier(kind,"quy")` trả `"quy"` khi tồn tại; thiếu → `""` + lỗi, **không hạ bậc** (ADR-08).
- **AC-17.6** `[G]` Hòm Quý ra đề Quý (đo `puzzle.tier` trong phản hồi service).

Ràng buộc determinism: **không đổi tham số 3 bậc cũ** — seed cũ vẫn sinh đề cũ (ADR-08). Một commit duy nhất thêm `quy`/`huyen_thoai` cho cả 12 kind, không có trạng thái nửa vời.

### US-18 — Hòm Huyền thoại (P1, Should)
- **AC-18.1** `[G]` Yêu cầu chuỗi 3 mini-game liên tiếp, giới hạn thời gian hiển thị rõ.
- **AC-18.2** `[G]` Sai giữa chuỗi → khoá 60 giây, reset về câu 1, không mất vật phẩm.
- **AC-18.3** `[T]` Thưởng luôn bậc Huyền thoại, không bị pity hạ bậc.
- **AC-18.4** `[G]` Duy nhất 1 hòm ở tầng 3; mở rồi không mở lại.

### US-19 — Hang tầng 2 (P1, Must)
- **AC-19.1** `[G]` Vào tầng 2 từ tầng 1 bằng lối rõ ràng (không dùng quick travel dev).
- **AC-19.2** `[G]` 8–10 phòng, 1 trại nghỉ, 3–5 nhánh, ≥ 1 lối tắt một chiều, ≥ 1 tường giả.
- **AC-19.3** `[G]` Tường giả mở bằng bắn công tắc ná hoặc soi đèn pin.
- **AC-19.4** `[G]` 5 hòm (Thường → Quý), mỗi hòm mini-game khác nhau.
- **AC-19.5** `[M]` `cave_rooms_2.json` hợp lệ; không phòng chồng phòng; mọi phòng nối được từ lối vào.
- **AC-19.6** `[G]` Trại nghỉ: hồi sinh, lưu, dịch chuyển về làng; dùng được sau khi ngất.
- **AC-19.7** `[Mới]` `[M]` `gen_secret_cave.py --floor 2` (và `--floor 3` ở gói 12) chạy lại cho cùng output — bake idempotent, artifact commit vào repo (P8 ngoại lệ duy nhất đã ghi).

Kiến trúc (ADR-06/D): mở rộng generator, `SecretCave.gd` đổi `META`/`BIN` hardcode thành `@export var floor := 1`; tầng nối bằng `anchors.stairs` + `CaveRules.can_descend(state)`; lối một chiều = corridor `one_way: true`.

### US-20 — Hang tầng 3 + 2 bẫy (P1, Must)
- **AC-20.1** `[G]` Tầng 3: 8–10 phòng, 1 trại, hòm Huyền thoại, **đá khắc** (mở cổng dịch chuyển R3).
- **AC-20.2** `[G]` Bẫy sàn sập: rơi xuống hồ ngầm tầng dưới, không mất đồ, không kẹt.
- **AC-20.3** `[G]` Bẫy khí ngủ: mờ màn + đi chậm 5 giây rồi hồi; không giết người chơi.
- **AC-20.4** `[T]` `TrapRules` đủ 6 loại; cooldown + điều kiện kích hoạt có test.
- **AC-20.5** `[G]` Ngất trong hang → tỉnh ở trại gần nhất, không mất KN.

### US-21 — Săn kho báu lậu (P1, Should)
- **AC-21.1** `[G]` Tầng 2–3 có kẻ tranh hòm; vô hiệu hoá theo `SubdueRules` (không máu).
- **AC-21.2** `[G]` Xong → công an tới nhận (đi bộ nếu xe không vào) → thưởng xu + huy hiệu.
- **AC-21.3** `[T]` Không trói kịp → kẻ tỉnh, bỏ chạy, không kẹt vĩnh viễn trong hình học.

## 6. Save v6 — ma trận migration (ADR-05)

Khoá mới: `profile/base`, `profile/crafts`. `SaveGame.VERSION: 5 → 6`, bump **một lần** trong R2.

| # | Trường hợp nguồn → đích | Kỳ vọng | Test |
|---|---|---|---|
| M1 | v4 → (v5) → v6 chuỗi | migrate đủ, kết quả = đường tắt M2 | `test_save_migration` |
| M2 | v4 → v6 trực tiếp | **giống hệt M1** (so sánh từng khoá) | `test_save_migration` |
| M3 | v5 → v6 | migrate đủ, giữ nguyên album/diary | `test_save_migration` |
| M4 | v6 round-trip (ghi→đọc→ghi) | không đổi byte ngữ nghĩa | `test_save_v6` |
| M5 | v6 thiếu khoá `base`/`crafts` | bù mặc định, không crash, 1 dòng log | `test_save_v6` |
| M6 | v6 khoá sai kiểu | bù mặc định, giữ phần còn lại | `test_save_v6` |
| M7 | file hỏng (parse lỗi) | vào save mới + `.bak` giữ bản cũ, không crash | `test_save_migration` |

Quy tắc ADR-05 áp nguyên văn: `_migrate_vN(d)` thuần; khoá thiếu/sai kiểu bù mặc định; giữ `.bak`; không đổi nghĩa khoá cũ. Người chơi R1 (v5) lên R3 sẽ đi v5→v6→v7 — R2 phải test đúng đường v5→v6, không chỉ v4→v6.

## 7. Sơ đồ Mermaid

### 7.1 Phụ thuộc 14 gói R2

```mermaid
flowchart TD
    R1["R1 đã đóng\n1.246 test xanh"] --> G1["G1 base.json+Rules+Actions"]
    G1 --> G2["G2 crafts+base_craft"]
    G1 --> G3["G3 TreeHouse+BasePanel"]
    G3 --> G4["G4 tủ+giường+bản đồ"]
    G3 --> G5["G5 bạn bè ghé"]
    G1 --> G6["G6 save v6"]
    G2 --> G6
    R1 --> G7["G7 puzzles 5 bậc\n+ resolved_tier — TRƯỚC mini-game"]
    G7 --> G8["G8 mini-game đợt 1"]
    G8 --> G9["G9 mini-game đợt 2"]
    G9 --> G10["G10 hòm Huyền thoại"]
    G7 --> G11["G11 hang tầng 2"]
    G11 --> G12["G12 tầng 3 + 2 bẫy + đá khắc"]
    G11 --> G13["G13 săn kho báu lậu"]
    R1 -.song song.-> G14["G14 S6/S7 tách file\nP7 ≤ 1.500 LOC"]
    G6 --> DONE["Cổng R2 đóng"]
    G10 --> DONE
    G12 --> DONE
    G13 --> DONE
    G14 --> DONE
```

### 7.2 Chế đồ — atomic (mở rộng §7.3 PRD.md)

```mermaid
sequenceDiagram
    participant P as Người chơi
    participant UI as BasePanel
    participant SVC as LocalService
    participant CR as CraftRules
    participant ST as CoreState

    P->>UI: chọn món, bấm "Chế"
    UI->>SVC: await request("base_craft", {id})
    SVC->>CR: can_craft(state, id)
    alt thiếu nguyên liệu / id lạ
        CR-->>SVC: cannot_craft
        SVC-->>UI: ok false — KHÔNG trừ gì
    else đủ
        SVC->>ST: trừ nguyên liệu, thêm vật phẩm (1 giao dịch)
        SVC-->>UI: ok true + events
        UI->>P: toast, số lượng cập nhật
    end
```

### 7.3 Hang tầng 2–3: xuống tầng, bẫy, ngất

```mermaid
flowchart TD
    F1["Tầng 1"] -->|"anchors.stairs + CaveRules.can_descend"| F2["Tầng 2\n8-10 phòng, trại, tường giả"]
    F2 --> F3{"Bẫy sàn sập?"}
    F3 -->|đứng lên| F4["rơi hồ ngầm tầng dưới\nkhông mất đồ, không kẹt"]
    F3 -->|không| F5["tiếp tục khám phá / hòm"]
    F2 -->|"can_descend tiếp"| F6["Tầng 3\nhòm Huyền thoại + đá khắc"]
    F6 --> F7{"Bẫy khí ngủ?"}
    F7 -->|dính| F8["mờ màn + chậm 5s\nrồi hồi, không chết"]
    F5 --> F9{"Ngất (thể lực = 0)"}
    F8 --> F9
    F9 -->|đúng| F10["tỉnh ở trại gần nhất\nkhông mất KN, dùng được dịch chuyển về làng"]
```

### 7.4 Migration save v6

```mermaid
flowchart LR
    V4["save v4"] --> MIG["migrate chain\nv4→v5→v6"]
    V5["save v5"] --> MIG5["migrate\nv5→v6"]
    MIG --> V6["save v6\nprofile/base\nprofile/crafts"]
    MIG5 --> V6
    V6 --> RT["round-trip v6"]
    V6 -.thiếu khoá / sai kiểu.-> BD["bù mặc định + log"]
    V6 -.file hỏng.-> BK[".bak → save mới\nkhông crash"]
```

## 8. Edge cases

| # | Edge case | Hành vi đúng | AC |
|---|---|---|---|
| E1 | Nâng căn cứ giữa lúc bạn đang ghé | không kẹt bạn, hình khối đổi không văng người chơi | 11.2, 15.4 |
| E2 | `base_upgrade` gửi `level:99` (params giả) | bỏ qua/clamp, `ok:false`, state không đổi | 11.3 (T2) |
| E3 | Chế món đúng lúc hết chỗ chứa đồ | `ok:false` rõ lỗi, không trừ nguyên liệu | 12.3 |
| E4 | Trưng bày mục album vừa xoá bởi chuyển mùa | giữ mục cũ, `ok:false` | 13.3 |
| E5 | Ngủ ở giường căn cứ đúng ngày lễ hội (R3 tương lai) | hành vi giống ngủ ở nhà, không special-case | 14.1 |
| E6 | Save v6 mở trên bản build cũ (R1) | build cũ bỏ qua khoá lạ, không crash | 16.2 |
| E7 | Hòm khoá 60s nhưng người chơi thoát game vào lại | đồng hồ còn tính theo state, không reset bằng restart | 17.3 |
| E8 | `chest_puzzle` trên hòm Quý nhưng kind thiếu bậc `quy` | `ok:false, error:"no_tier"` — không âm thầm hạ đề Thường | 17.5, ADR-08 |
| E9 | Đóng mini-game giữa chừng (nhận call/fade app) | hòm giữ trạng thái, không mất lượt, không deadlock input | 17.2 |
| E10 | Chuỗi Huyền thoại: tắt game sau câu 2 | reset về câu 1 khi mở lại, không giữ "nửa chuỗi" | 18.2 |
| E11 | Rơi sàn sập xuống tầng dưới khi đang cầm đèn pin | không kẹt hình học, lên lại được bằng stairs | 20.2 |
| E12 | Ngất đúng lúc 2 bẫy cùng lúc | 1 kết quả ngất, về trại, không double-state | 20.5 |
| E13 | Kẻ tranh hòm bị trói đúng lúc ngắt game | không lưu state "trói dở", load lại sạch | 21.3 |
| E14 | Generator hang chạy lại sau khi đổi tham số | artifact commit; CI đỏ nếu `floorN_meta.json` lệch bake | 19.7 |
| E15 | Tách S6/S7 đụng vùng > 40 tham chiếu chéo | **không tách** vùng đó (ADR-04), ghi lại trong TECH-PLAN | G14 |

## 9. Rủi ro & giả định

**Rủi ro:**

- 🔴 **S6/S7 tách file** — mỗi lần tách là cơ hội đỏ 1.246 test; luật diff "chỉ di chuyển" + shim 1 dòng + cổng mỗi bước (ADR-04).
- 🔴 **Đỏ suite cũ** khi mở `puzzles.json` 5 bậc / sửa `resolved_tier` — đã chốt làm **trước** mini-game để chỉ sửa 1 bộ test.
- 🟡 **643 plain ctex + asset** đã đóng ở W1.3 (985 MB) — hang tầng 2/3 thêm mesh mới: giữ archae artifact nhỏ (bake 906 KB hiện tại), đo lại get-size cuối R2 ≤ 1,0 GB.
- 🟡 **Kẻ tranh hòm (AI)** — dùng `EnemyMind`/`SubdueRules` sẵn có; test kẹt hình học là bắt buộc trước khi gọi xong.
- 🟡 Test tăng +250–350 sau D: nếu CI > 10 phút, tăng shard 6 trước khi cắt test (TECH-PLAN §9.3).

**Giả định (cần kiểm chứng khi implement, không phải số đo được):**

- Giá căn cứ 200/600/1.500/3.500/8.000 xu lấy từ spec §4 — đã có trong PRD, không tự đặt.
- Số món chế "≥ 6" và 6 loại vật liệu chết là ngưỡng tối thiểu từ PRD.md; số cuối lấy theo `crafts.json` thực tế khi viết.
- "8–10 phòng/tầng" là khoảng thiết kế, chốt cụ thể khi layout tầng 2.

## 10. Cổng nghiệm thu R2 (Definition of Done)

| Cổng | Điều kiện |
|---|---|
| Mỗi gói | Commit riêng + `run_gate` xanh (parse + full suite ≥ 1.246/0 + boot smoke) + CI xanh |
| T3 Data | `DataStore.problems() == []` với 5 bảng mới: `base.json`, `crafts.json`, `puzzles.json` (5 bậc), `cave_rooms_2/3.json`, `traps.json` (ADR-07) |
| P7 | `SceneRebuilder.gd` ≤ **1.500 LOC** cuối R2 (từ 2.960 dòng vật lý hiện tại) |
| Save | Ma trận M1–M7 §6 xanh; `.bak` trước khi ghi |
| Golden `[G]` | Mọi AC `[G]` US-11→US-21 có ảnh/log trong `artifacts/` |
| Kinh tế | AC-12.4 (không vật liệu chết) + không đổi giá/trần đã phát hành |
| Release | Boot smoke + FPS không giảm > 5% trên máy tham chiếu; get-size AAB ≤ 1,0 GB |

---

*Lịch sử phiên bản:*

| Phiên bản | Ngày | Thay đổi |
|---|---|---|
| 1.0 | 2026-11-16 | Bản đầu: chốt 14 gói + cổng từng gói, AC chi tiết US-11→US-21 (mở rộng từ PRD.md, không đánh lại số), ma trận save v6, 15 edge cases |
