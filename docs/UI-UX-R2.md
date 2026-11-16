# UI-UX R2 — Mạch "Căn cứ" (BasePanel · Tủ trưng bày · Giường · Bản đồ kho báu · Touch mini-game)

| | |
|---|---|
| **Dự án** | Mùa Hè Năm Ấy — Godot 4.7.2 + GDScript, `D:\game` |
| **Tài liệu** | Đặc tả UI/UX riêng mạch C của R2 + hướng touch mini-game mạch D. Là **phụ lục C** của `docs/UI-UX.md` v1.4 — mọi quy tắc chung (token, pattern panel, HUD, a11y, responsive) lấy từ đó, tài liệu này không lặp lại mà chỉ ghi **nới rộng** |
| **Phiên bản** | 1.0 — 2026-11-16 |
| **Tác giả** | @UI-Designer |
| **Nguồn** | `docs/PRD-R2.md` v1.0 @ `5781926` (US-11→US-15, AC-11.x→15.x, edge E1/E2/E4/E5) · `docs/TECH-PLAN-R2.md` v1.0 @ `8117629` (AR1, AR2, AR6, §3 G1→G10, §6 phân công) · `docs/UI-UX.md` v1.4 (§1–§5, §6.7, §6.8, §8, §13) |
| **Đo từ code** | `game/life/village/Home.gd` (`sleep()` :238, `_sleep_wake()` :255, prompt "E · Ngủ" :178) · `game/puzzle/PuzzlePanel.gd` (720 px min, status 660×26) · `game/ui/AlbumPanel.gd` (khung 1120×648, ô 190×182) · `game/ui/MapPanel.gd` (giấy `#faf5e6`, rail 42 px) · `game/menu/RpgMenuFrame.gd` + `RpgMenuTheme.gd` (token giấy) · `assets/data/materials.json` (6 vật liệu) · `assets/data/puzzles.json` (4 kind hiện có) |
| **Trạng thái** | Thiết kế — **docs-only, không code, không scene, không schema mới**. `base.json`/`crafts.json`/8 kind mini-game mới **chưa tồn tại** (G1/G2/G7–G9 của SWE); mọi tham chiếu tới chúng là ràng buộc đầu ra cho SWE, không phải hiện trạng |
| **Ràng buộc** | Godot **Control node dựng bằng script, không `.tscn`** (UI-UX §1.4). UI không ghi state — chỉ gọi action, vẽ lại từ `events` (UI-UX §1.5). Không thêm phím chữ mới (UI-UX §9.2). Không đụng `.commandcode/` |

> Mọi kích thước là **logical px trên canvas 1280×720**; "dp" = đơn vị cảm ứng trên điện thoại (scale 0.5 → nút 88 px = 44 dp, UI-UX §1.2). Nếu tài liệu này lệch `UI-UX.md` về quy tắc chung, **UI-UX.md thắng**.

---

## 0. Năm quyết định chính

1. **BasePanel là một panel giấy duy nhất, 3 tab dọc + 2 nút chân** — không phải 5 màn hình riêng. Mở bằng `E` ở cửa chòi (mode HUD `CanCu`, UI-UX §6), khung tái dùng `MenuFrame` 1080×624.
2. **Tủ trưng bày KHÔNG có dữ liệu riêng.** Tab Trưng bày vẽ lại từ **Album** qua `AlbumRules` (đọc), action duy nhất là `base_display {slot, album_id}` (AR2). Album rỗng/mục bị xoá → **giữ mục cũ**, không crash (E4, AC-13.3).
3. **Giường không có luồng ngủ thứ hai.** Chỉ 1 prompt + 1 `ConfirmSheet`, rồi gọi **đúng chuỗi `sleep()` hiện có** của `Home.gd` (AR6). Không thiết kế UI mới nào cho việc ngủ.
4. **Bản đồ kho báu là chính nó là bản đồ giấy sẵn có** — overlay 3 ghim lên `MapPanel`, không vẽ engine bản đồ thứ hai. Ghim lấy từ `base.json` → `treasure_spots`, không lập bảng dữ liệu thứ 6 (TECH-PLAN-R2 §3-G4).
5. **Touch mini-game: mỗi kind đúng 1 nguyên thuỷ tương tác, ưu tiên tap** — kế thừa bảng cơ chế UI-UX §6.7, tài liệu này chốt **số đo tối thiểu + phản hồi chạm** cho từng kind để SWE không phải đo lại.

---

## 1. Ràng buộc thật đọc từ repo (không tự đặt)

| # | Thực tế | Nguồn | Hệ quả cho thiết kế này |
|---|---|---|---|
| 1 | Canvas 1280×720, stretch `keep`; điện thoại scale 0.5 | `project.godot`, UI-UX §1.1–1.2 | Mọi nút trong panel: **chuột 42–56 px → touch 88 px** (44 dp); nút phụ 72 px |
| 2 | Panel pattern: `Control` + `PRESET_FULL_RECT` + `process_mode ALWAYS` + pause + `signal closed` + `queue_free()`, **không `.tscn`** | `PuzzlePanel.gd:31-124`, UI-UX §1.4 | `BasePanel.gd` dựng y nguyên pattern này |
| 3 | Khung menu giấy 1080×624 (Menu) / 1120×648 (Album); dải đầu/cuối 66/70; token `DARK/PAPER/BAND/GILT/CREAM`, mực `#2b2016`/`#422e1d` | `RpgMenuFrame.gd`, UI-UX §1.3 | BasePanel dùng khung **1080×624** (không phải cỡ Album) |
| 4 | Luồng ngủ hiện có: prompt "E · Ngủ" → `sleep()` → khoá di chuyển → fade `combat_hud` 0,9 s → hồi đủ vitals → clock nhảy sáng 6:00 → `save_now()` → toast "Ngủ một giấc ngon lành. Đã lưu." | `Home.gd:178, 238-281` | Giường căn cứ **gọi lại đúng chuỗi này** — xem §4 |
| 5 | Bản đồ giấy: nền `#faf5e6` + mực `#29211a`, rail phải 42 px, lề 22 px, tap-vs-kéo 26 px/600 ms | `MapPanel.gd:21-42` | Overlay kho báu tôn trọng các hằng số này — xem §5 |
| 6 | 6 vật liệu: Tre, Gỗ, Dây thừng, Sắt vụn, Đá màu, Ngọc hang | `materials.json` | CostRow hiển thị đúng 6 tên này, kèm số **đang có / cần** |
| 7 | Mini-game frame: panel min **720 px** rộng, gợi ý 660, dòng trạng thái 660×26, "Bỏ (Esc)" 96×34, chip bậc viền màu rarity | `PuzzlePanel.gd:63-103` | 8 scene mới **tái dùng frame này**, chỉ thay sân chơi giữa — xem §6 |
| 8 | `base.json`, `crafts.json`, `profile/base`, `profile/crafts`, 8 kind mới **chưa tồn tại** | TECH-PLAN-R2 §1 baseline | Mọi nhắc tới là đặc tả **đầu ra** cho G1–G10 |
| 9 | Giá căn cứ 5 cấp: 200 / 600 / 1.500 / 3.500 / 8.000 xu — số phát hành, **không đổi** | PRD-R2 §5 US-11, AC-11.2 | CostRow/ConfirmSheet lấy giá từ `BaseRules.cost(n)` đọc `base.json`, **không hardcode UI** |

---

## 2. Luồng màn hình

```mermaid
graph TD
  W[Thế giới] -->|"E ở cửa chòi (mode CanCu)"| BP[BasePanel — sổ giấy 1080×624]
  BP -->|"TabRail C3"| T1[Nâng cấp]
  BP --> T2[Xưởng chế]
  BP --> T3[Trưng bày]
  BP -->|"nút chân trái"| NG[ConfirmSheet Ngủ → chuỗi sleep() của Home.gd]
  BP -->|"nút chân phải"| MK[Bản đồ kho báu — MapPanel + 3 ghim]
  T3 -->|"chọn 1 mục đã gặp"| ACT[base_display slot, album_id]
  MK -->|"tap ghim"| TT[Toast tên vùng kho báu]
  BP -->|"Esc / nút X / đóng"| W
  NG --> W
  MK -->|"Esc / nút pin tắt"| W
```

**Ba quy tắc luồng (kế thừa UI-UX §2, chốt thêm cho R2):**

1. **Một cửa vào BasePanel** — `E` ở điểm tương tác cửa chòi (cùng cơ chế `InteractionRouter` như rương nhà, `Home.gd:191 _nearest`). Không hotkey mới, không nút HUD mới. Cấp 0 (chưa có căn cứ) vẫn mở được panel: tab Nâng cấp là nơi mua cấp 1.
2. **Đóng là quay về đúng chỗ đã mở:** đóng BasePanel → game, người chơi đứng tại cửa chòi. Bản đồ kho báu mở **từ chân BasePanel** → khi đó `Esc` đóng về **BasePanel** (panel vẫn mở phía dưới, không mở lại từ đầu), `Esc` lần 2 đóng BasePanel về game. Đúng luật "chỉ một lớp modal tại một thời điểm" — bản đồ kho báu là lớp thay thế nội dung panel, không phải modal chồng modal.
3. **`_ui_menu_active()` phải biết BasePanel đang mở** (nối dây bắt buộc, UI-UX §13.2) — thiếu là người chơi bị bắn trong lúc đọc sổ căn cứ. Bản đồ kho báu mở trong BasePanel tính là cùng một UI menu.

**Trạng thái mở/khóa theo cấp (nguồn: AC-12.1, AC-13.1, AC-14.2, US-15):**

| Khả năng | Cấp yêu cầu | Dưới ngưỡng |
|---|---|---|
| Mở BasePanel | 0 (mọi lúc) | — |
| Tab Nâng cấp | 0 | — |
| Tab Xưởng chế | ≥ 2 | tab khoá + banner "Cần căn cứ cấp 2 — nâng cấp để mở xưởng" |
| Tab Trưng bày | ≥ 3 | tab khoá + "Cần căn cứ cấp 3" |
| Nút chân Bản đồ kho báu | ≥ 4 | ẩn nút, thay bằng 1 dòng mực nhạt "Bản đồ kho báu mở ở cấp 4" |
| Nút chân Ngủ | ≥ 1 | ẩn cả hai nút chân khi chưa có căn cứ (chỉ còn tab Nâng cấp) |

---

## 3. BasePanel — đặc tả

### 3.1 Khung

```
┌ SỔ CĂN CỨ ──────────────────────────────── cấp 3/5 ─┐ 1080×624, MenuFrame giấy
│ [Nâng cấp]  │  CĂN CỨ CẤP 3 — "Nhà sàn"             │ dải đầu 66 + dải cuối 70
│ [Xưởng chế] │  ┌─────────────────────────────────┐   │ TabRail dọc C3: mục 48 px
│ [Trưng bày] │  │  vùng nội dung tab ~820×430     │   │ (touch 88), lề 24/18
│             │  └─────────────────────────────────┘   │
├─────────────────────────────────────────────────────┤
│ [Ngủ một đêm]                    [Bản đồ kho báu]    │ nút chân 56 px (touch 88)
└───────────────────────────────────────────────────────┘
```

- Tiêu đề dải đầu: Baloo2 700, "SỔ CĂN CỨ" trái; phải là **chip cấp "cấp 3/5"** (mực trên dải `BAND`, dùng `CREAM`).
- Phím: `Tab`/`←→` chuyển tab, `Esc` đóng, `Enter` kích hoạt nút focus — đúng UI-UX §9.2, **không phím chữ**.
- Panel mở/đóng 140/100 ms ease_out/ease_in, `ui_open`/`ui_click` (UI-UX §10).

### 3.2 Tab Nâng cấp (G1/G3 — AC-11.1→11.5)

**Bố cục trên xuống:** (a) tên cấp hiện tại + hình khối, (b) giá cấp sau, (c) 6 dòng vật liệu, (d) nút nâng cấp.

| Hạng mục | Đặc tả |
|---|---|
| Hình khối cấp hiện tại | 320×200, mực vẽ khối `WAX`/mực nhạt trên giấy (đúng luật 2 màu chữ trên giấy, UI-UX §1.3). 5 cấp phải đổi **silhouette**: 1 = 4 cọc + mái lá; 2 = có sàn + xưởng; 3 = tủ + giường; 4 = gác lửng + cột; 5 = có chòi 2 mái + bồn nước. Tiêu chí nhìn: phân biệt được cấp 1 với cấp 3 **từ panel mà không đọc số** (đối chiếu tiêu chí ngoài trời UI-UX §7.3) |
| Giá cấp sau | `CounterPill` C4: "Lên cấp 4 — 3.500 xu". Cấp 5 → dòng "Đã đủ đẹp — căn cứ hoàn thiện" thay cho giá, **không disable trống** (UI-UX §8) |
| 6 dòng vật liệu | `CostRow` C10, mỗi dòng: tên (Tre, Gỗ, Dây thừng, Sắt vụn, Đá màu, Ngọc hang) + "đang có / cần" 2 cột số. Đủ: dấu ✓ màu thành công `#6fcf5a` **chỉ icon, không tô nền**. Thiếu: dấu ✗ đỏ `#d24a3f` + "**thiếu 2**" + 1 dòng mực nhạt gợi ý nơi lấy (Tre/Gỗ: bờ suối; Dây thừng: chòi đồ; Sắt vụn: bãi phế liệu; Đá màu/Ngọc hang: hang tầng 1 —文案 ghi trong `hints.json` style) |
| Nút Nâng cấp | 96×34 (touch 88×88), chữ "Nâng cấp — 3.500 xu". Đủ → bấm được; thiếu → **mờ + lý do ngay dưới nút** ("Còn thiếu 2 Đá màu"), không bao giờ disable câm |
| Xác nhận tiêu xu | Bấm → `ConfirmSheet` C15 480×200: "Nâng cấp lên cấp 4? Tiêu 3.500 xu và nguyên liệu." + 2 nút "Nâng cấp"/"Để sau". Chỉ khi người chơi xác nhận mới gọi action `base_upgrade {}` (AC-11.1 "UI xác nhận trước khi trừ") |

**Nối dây state (UI-UX §1.5, không scalar mới):**

| Việc | AI làm | AI không làm |
|---|---|---|
| Giá/khoá vật liệu | đọc `BaseRules.cost(n)` + state `profile/materials` | hardcode 3.500 trong UI |
| Trừ xu | action `base_upgrade` trả `Events.spend` → panel vẽ lại | UI tự trừ `inventory.coins` |
| Không đủ | service `ok:false, error:"cannot_afford"` + `missing:[...]` → panel tô lại đúng dòng thiếu | UI tự kiểm tra rồi chặn |
| Nâng lúc bạn đang ghé (E1) | action xong → chỉ vẽ lại panel + hình khối ngoài trời; bạn NPC giữ vị trí, không văng người chơi | re-spawn cả scene |
| Params giả (E2) | lỗi từ service hiển thị bằng toast; UI không gửi gì ngoài `{}` | UI kèm `level` tự chế |

**Trạng thái (đủ 6):** loading = hình khối mờ 200 ms; empty = cấp 0 copy "Một tấm ván và một ước mơ" (giữ câu UI-UX §8); error = banner "Không đọc được căn cứ" + Thử lại; success = hình khối mới mọc 600 ms ease_out + âm `build` (UI-UX §10) + toast "Nâng cấp xong! Căn cứ cấp 4"; disabled = thiếu (nút mờ + lý do); locked = cấp 5 "Đã đủ đẹp".

### 3.3 Tab Xưởng chế (G2 — AC-12.1→12.5)

| Hạng mục | Đặc tả |
|---|---|
| Lưới | 2 cột × cuộn dọc, mỗi món là `RecipeRow` C11: tên + icon món + 3 chip nguyên liệu ("2 Tre · 1 Dây thừng · 8 xu"). Cao 64 px, touch 88 |
| Chip nguyên liệu | mỗi chip hiện "số cần"; đủ = viền mực, thiếu = viền đỏ `#d24a3f` + số thiếu trong ngoặc "Sắt vụn (thiếu 3)" |
| Bộ đếm | mỗi món có nhãn nhỏ "đã chế 2" từ `profile/crafts.made` (AR1) — động lực sưu tầm, không thêm meta mới |
| Chế | bấm món → action `base_craft {id}`; đủ → trừ đúng/thêm đúng qua events, toast "Chế được: …" (AC-12.3); thiếu → `ok:false, error:"no_materials"`, **không trừ gì**, toast lỗi đủ |
| Món lỗi dữ liệu | công thức trỏ id không tồn tại → `problems()` đã báo (T3), **panel bỏ qua món**, không crash (AC-12.5) — lưới chỉ vẽ món hợp lệ |
| Khoá cấp | căn cứ < 2: **cả tab** khoá (xem §2), không phải từng món |

**Trạng thái:** loading = lưới xương 200 ms; empty = "Chưa có công thức nào — nâng cấp căn cứ để mở xưởng" (EmptyState C13); error = món lỗi bị bỏ, banner 1 dòng; success = toast + chip số cập nhật; disabled = thiếu nguyên liệu (chip viền đỏ + số thiếu); locked = cấp < 2.

### 3.4 Tab Trưng bày (G4 — AC-13.1→13.4, E4)

**Nguyên tắc vàng: tủ là "gương soi Album", không phải kho thứ hai.** UI không cache dữ liệu album; mỗi lần mở tab đều đọc tươi qua `AlbumRules` (chỉ đọc), đúng kiến trúc ADR-06/C và AR1 (`profile/crafts.display = {slot_id: album_id}` — chỉ lưu **con trỏ id**, không lưu tên/ảnh).

| Hạng mục | Đặc tả |
|---|---|
| Ô trưng bày | đầu tab: 3 ô trưng bày lớn 190×182 (tái dùng `AlbumCard` C9), viền son `WAX` khi đang trưng bày, kèm nhãn tên món + nơi gặp (đọc từ Album) |
| Chọn mục | dưới ô: lưới cuộn các mục Album **đã gặp** (chỉ mục đã mở — mục chưa gặp **không xuất hiện**, không lộ tên, đúng AC-06.3 nguyên tắc Album) |
| Đổi mục | tap/chọn 1 mục → action `base_display {slot, album_id}` → `Events.put` → **đổi ngay trong 1 frame**, không reload panel (AC-13.2) |
| Album rỗng (AC-13.4) | 3 ô trống + EmptyState C13: "Chưa có gì để trưng bày — ra ngoài sưu tầm rồi quay lại nhé" |
| Mục bị xoá giữa 2 lần mở (E4, AC-13.3) | service trả `ok:false, error:"bad_album"` → **giữ nguyên mục cũ trong ô**, toast "Mục này không còn trong Album — tủ giữ món cũ". Không bao giờ để ô trống=văng |
| Id lạ | tương tự `bad_album` — giữ mục cũ, không crash (test T cấp service đã khoá) |

**Trạng thái:** loading = ô mờ 120 ms; empty = xem trên; error = giữ mục cũ + toast; success = đổi ngay + chấm son 1 lần; disabled = —; locked = cấp < 3 (cả tab).

**Đồ hoà ngoài panel:** món đang trưng bày hiện **trên hình khối căn cứ ngoài trời** (trên kệ/bệ ở cấp 3+) — đây là phần thưởng xã hội của tủ, không cần tương tác.

---

## 4. Giường ngủ — tái dùng luồng hiện có (AR6, AC-14.1, E5)

**Thiết kế UI = 2 thứ đã có, không hơn:**

1. **Prompt:** ở gần giường căn cứ → `PromptLine` hiện "**E · Ngủ**" — **đúng từng chữ** prompt giường nhà (`Home.gd:178`). Trên touch: nút E 88 px hiện cùng prompt như mọi tương tác (UI-UX §5.3).
2. **Xác nhận:** bấm E → `ConfirmSheet` C15: "Ngủ đến sáng mai? Tiến trình sẽ được lưu." → "Ngủ" / "Để sau".

Sau khi xác nhận, **không có UI mới nào** — chuỗi tiếp theo là của `Home.gd` (nâng lên dùng chung nếu còn gắn cứng node nhà, đúng phương án AR6 "raising thành 1 refactor nhỏ có test, ghi trong PR của G4"):

```
khoá di chuyển → play_clip("LayToIdle") → fade đen 0,9 s (combat_hud)
→ hồi đủ HP/thể lực/nội lực → clock nhảy sáng 6:00 (clock.free_day += 1)
→ save_now() → toast "Ngủ một giấc ngon lành. Đã lưu." → fade về
```

Toast giữ **nguyên văn** câu của `Home.gd:278` — hai cái giường nói cùng một câu, người chơi không phải học lại.

**E5 (ngủ đúng ngày lễ hội R3 tương lai):** không special-case — giường căn cứ gọi cùng handler nên hành vi lễ hội (nếu có sau này) rơi vào luồng chung. Thiết kế này **không có nhánh riêng** cho ngày nào cả.

**Không làm:** không giường thành điểm save riêng kiểu mới (đã có `save_now` trong chuỗi), không chọn giờ dậy, không thêm hiệu ứng ngủ riêng, không khoá Sổ/Túi khi ngủ.

**Kiểm nghiệm thu:** ngủ ở căn cứ và ngủ ở nhà cho **cùng 1 chuỗi toast/clock/save** — đối chiếu 2 lần chạy bằng log, khác nhau ở đâu là sai AR6.

---

## 5. Bản đồ kho báu (G4 — AC-14.1→14.3)

**Không vẽ bản đồ mới.** Overlay 3 ghim lên `MapPanel` giấy sẵn có (nền `#faf5e6`, mực `#29211a`, rail phải 42 px — mọi hằng giữ nguyên).

| Hạng mục | Đặc tả |
|---|---|
| Nguồn ghim | `base.json` → `treasure_spots` (3 điểm, TECH-PLAN-R2 §3-G4) — id + vị trí + tên vùng; **không** sinh ghim trong UI |
| Ghim | chấm son `WAX #7d2620` 14 px + vòng mực 20 px (tương phản ≥ 3:1 trên giấy sáng, UI-UX §9.1). Cạnh ghim **không** hiện tên kho báu — chỉ tên vùng khi tap |
| Đã mở | hòm kho báu đã mở → **ghim biến mất hẳn**, không mờ, không gạch chéo (AC-14.2/14.3) — "mở rồi" không phải trạng thái cần nhìn |
| Số ghim | đúng 3 điểm chưa mở tại một thời điểm, không quá (AC-14.3) — service đảm bảo, UI chỉ vẽ những gì data cho |
| Tap ghim | toast 1 dòng tên vùng ("Kho báu · bãi đá sau thác") — không mở panel mới, không lộ phần thưởng |
| Cử chỉ | kế thừa MapPanel: kéo pan > 26 px, chạm 2 lần phóng to (UI-UX §5.4). Ghim chạm được: vùng chạm 88 px quanh chấm (bản thân ghim 14 px) |
| Cửa vào | nút chân BasePanel "Bản đồ kho báu" (cấp ≥ 4). **Không** thêm nút HUD riêng, không phím mới |
| Cửa ra | `Esc` → về BasePanel (panel còn mở), không về thẳng game |

**Trạng thái:** loading = mờ giấy 200 ms; empty = "Không còn kho báu nào — hòm đã nhặt hết rồi" (đã mở đủ 3); error = "Không đọc được bản đồ" + Đóng; success = ghim biến mất ngay khi hòm mở (đọc state, không cần đóng/mở lại); disabled = —; locked = cấp < 4 (nút chân ẩn + 1 dòng lý do, §2).

---

## 6. Touch mini-game — 8 kind mới (G8/G9, AC-17.1→17.6)

**Kế thừa toàn bộ shell** `PuzzlePanel` (720 px, gợi ý 660, status 660×26, chip bậc, "Bỏ (Esc)") + luật chung UI-UX §6.7: tap được thì không kéo; kéo thì snap ≥ 24 px + phản hồi "đã bắt" ngay; khoá 60 s + **đổi đề** khi sai (AC-17.3, E7 đồng hồ theo state không reset bằng restart); thoát giữa chừng → `ConfirmSheet` "Bỏ hòm? (vẫn khoá 60 s)" (E22); E9 đóng giữa chừng không mất lượt, không deadlock input.

Bảng dưới chốt **nguyên thuỷ + số đo tối thiểu** từng kind — mỗi kind đúng 1 cơ chế, không trùng (rủi ro R2-6/K5 "nhàm"; review bảng này trước khi làm kind thứ 2):

| # | Kind | Nguyên thuỷ (chạm) | Bàn phím | Số đo tối thiểu | Phản hồi khi chạm |
|---|---|---|---|---|---|
| 1 | Ghép tranh trượt | **tap** ô kề ô trống | mũi tên | ô ≥ 88×88 px; sân ≥ 640×360 | ô nhún 90 ms về chỗ mới |
| 2 | Mê cung bi | **kéo nghiêng** 1 ngón (vector kéo → nghiêng bàn, không gyro) | mũi tên | bi ≥ 32 px; cảm ứng nghiêng khởi đầu sau 8 px kéo | bóng đổ nghiêng theo, "đã bắt" ngay khi chạm |
| 3 | Cân đĩa đá | **kéo–thả** quả cân vào rãnh | pick bằng phím số | quả cân ≥ 56 px; snap 24 px; rãnh sáng viền khi gần | quả cân sáng viền khi được nhặt |
| 4 | Dân gian / ghép chữ | **tap** chữ cái theo thứ tự | bàn phím thật (không dùng OSK hệ thống trên touch) | chữ ≥ 56×72 px (vẫn ≥ 88 vùng chạm); bàn phím ảo **tự vẽ** trong panel | chữ in đậm + dịch 2 px khi được chọn |
| 5 | Gương dẫn sáng | **tap** gương xoay 45° (không kéo xoay — dễ trượt ngón) | Tab + Enter | gương ≥ 72 px | gương quay 120 ms ease_out; tia vẽ lại ngay |
| 6 | Tháp Hà Nội | **tap** cột nguồn → tap cột đích (2 tap, không kéo) | chọn cột bằng 1/2/3 | đĩa ≥ 40 px cao; cột chạm 88 px | đĩa nguồn sáng viền sau tap 1; đĩa bay 150 ms tới đích sau tap 2 |
| 7 | Ô ăn quan | **tap** ô để bốc | phím chọn ô | ô ≥ 88×88; **preview** sỏi sẽ rải hiện ngay khi ngón chạm ô (chưa nhấ�) | ô viền son khi chọn; sỏi rải từng viên 60 ms |
| 8 | Sokoban (đẩy tượng) | **vuốt** theo hướng, 1 ô/vuốt, không quán tính | mũi tên | lượt vuốt ≥ 26 px mới tính (khớp ngưỡng tap-vs-kéo MapPanel) | tượng trượt 100 ms tới ô kế; tường "đụng" rung 60 ms nếu đẩy không được |

**Luật thiết kế chung 8 kind (trả PR nếu vi phạm):**

- **Cùng seed → cùng đề** (AC-17.1) — UI không sinh đề; `Rules.generate/verify` thuần, panel chỉ vẽ.
- **Đề theo bậc hòm** (AC-17.6): đọc `puzzle.tier` từ **phản hồi service**, không đo màu chip UI.
- **Không hạ bậc âm thầm** (AC-17.5, E8): kind thiếu bậc `quy` → status "Hòm này kẹt rồi" + Đóng (đúng hàng "Mini-game" bảng trạng thái UI-UX §8), không vẽ đề Thường thay thế.
- **Chỉ 1 chế độ input mỗi kind** — chuột mô phỏng đúng nguyên thuỷ chạm (tap=tập click, vuốt=drag), không có đường riêng cho desktop; phím là **tắt phụ**, không có phím thì vẫn chơi được trọn vẹn bằng chuột/chạm (AC-17.2 "không cần phím tắt riêng").
- Màn hình nhỏ nhất: 1080×2400 landscape (scale 0.5) — sân 640×360 = 320×180 dp, ô nhỏ nhất 40 px = 20 dp vẫn chạm được qua vùng chạm 88 px quy tắc riêng cho từng kind (bảng trên).
- **Hòm Huyền thoại (G10):** không kind thứ 9 — là **tổ hợp chuỗi 3 đề từ các kind đã có**; UI thêm đúng `ChainPips` C17 (3 chấm) + đồng hồ đếm ngược cạnh tiêu đề, sai giữa chuỗi → khoá 60 s + reset về câu 1 (E10), thưởng đọc tier từ phản hồi service (AC-18.3).

---

## 7. Bảng trạng thái toàn cục (bổ sung UI-UX §8)

| Màn hình | Loading | Empty | Error | Success | Disabled | Locked |
|---|---|---|---|---|---|---|
| BasePanel | hình khối mờ 200 ms | cấp 0: "Một tấm ván và một ước mơ" | "Không đọc được căn cứ" + Thử lại | nâng cấp: hình mọc 600 ms + toast | thiếu vật liệu: nút mờ + lý do | cấp 5: "Đã đủ đẹp" (không disable trống) |
| Tab Xưởng chế | lưới xương 200 ms | "Chưa có công thức nào — nâng cấp để mở xưởng" | món lỗi bị bỏ qua + banner 1 dòng | "Chế được: …" + chip cập nhật | chip nguyên liệu viền đỏ + số thiếu | cấp < 2: cả tab + banner |
| Tab Trưng bày | ô mờ 120 ms | "Chưa có gì để trưng bày — ra ngoài sưu tầm rồi quay lại nhé" | giữ mục cũ + toast "Mục này không còn trong Album" | đổi ngay 1 frame, không reload | — | cấp < 3: cả tab |
| Giường | — (fade 0,9 s của luồng ngủ) | — | — | toast nguyên văn "Ngủ một giấc ngon lành. Đã lưu." | — | căn cứ < 1: không có giường |
| Bản đồ kho báu | mờ giấy 200 ms | "Không còn kho báu nào" | "Không đọc được bản đồ" + Đóng | ghim biến mất ngay khi hòm mở | — | cấp < 4: nút ẩn + 1 dòng lý do |
| Mini-game 8 kind mới | sân mờ 100 ms | — | đề lỗi → "Hòm này kẹt rồi" + Đóng, không trừ đồ | thắng: hòm mở + toast phần thưởng | sai → khoá 60 s + đổi đề (E22) | thiếu bậc → lỗi rõ, **không hạ bậc** (E8) |
| Chuỗi Huyền thoại | như mini-game | — | như trên | thưởng bậc Huyền thoại, `ChainPips` 3/3 | giữa chuỗi sai → reset câu 1 (E10) | khoá 60 s theo state (E7) |

Mọi trạng thái "không làm được" phải nói **thiếu gì + lấy ở đâu** (UI-UX quyết định 6) — không có ô "câm" nào trong bảng trên.

---

## 8. Accessibility & responsive (kế thừa + chốt thêm)

- **Tương phản:** trên giấy chỉ 2 mực `#2b2016` / `#422e1d`; `GOLD` trên giấy bị cấm (1.3:1). Dấu ✓ đỏ/lục luôn kèm chữ/số — không màu là tín hiệu duy nhất (UI-UX §3.1, §9.1).
- **Focus:** vòng 2 px `WAX` trên giấy; **mọi nút trong BasePanel bật `focus_mode`** — không lặp lỗi `FOCUS_NONE` của `JournalPanel` (UI-UX §9.2, UI-7); `Tab` cuối cùng quay về đầu panel.
- **Bàn phím:** `Tab`/`←→`/`Enter`/`Esc` thôi. Không phím chữ mới — kể cả cho mini-game (AC-17.2: phím chỉ là tắt phụ).
- **Chữ:** tối đa 3 cỡ/màn; câu ≤ 2 dòng; số luôn kèm đơn vị ("3.500 xu", "còn 60 s"); không "vài/một chút" — luôn là số (UI-UX §9.3).
- **Chuyển động:** mọi animation ≤ 250 ms trừ hình mọc 600 ms (đã có trong UI-UX §10) và fade ngủ 0,9 s (có sẵn trong luồng); không nhấp nháy > 3 Hz.
- **Ma trận kiểm thiết bị:** BasePanel + 1 mini-game mỗi loại tap/kéo/vuốt phải chụp ở **D1 desktop, T1 tablet, T2 điện thoại 20:9** (`--touch-controls`, UI-UX §11.2). Checklist 8 điểm ảnh chụp áp nguyên (UI-UX §11.4) — đặc biệt điểm 8: không nút panel chồng joystick/E/Nhảy khi panel đóng mở trên touch.

---

## 9. Bàn giao @SWE-Builder

### 9.1 Đường dẫn file (theo pattern UI-UX §13.1)

| Việc | File | Ghi chú |
|---|---|---|
| Panel căn cứ | `game/ui/base/BasePanel.gd` | 1 file nếu ≤ 600 dòng, tách `UpgradeTab.gd`/`CraftTab.gd`/`DisplayTab.gd` nếu vượt |
| Bản đồ kho báu | mở rộng `game/ui/MapPanel.gd` | overlay ghim ~80 dòng, không lặp khung |
| Mini-game 8 kind | `game/puzzle/scenes/<kind>_scene.gd` ×8 + `game/core/puzzles/<kind>_rules.gd` ×8 | frame tái dùng `PuzzlePanel` nguyên vẹn |
| Nối dây | `GameHUD` (`base_open()`), `SceneRebuilder._ui_menu_active()`, điểm tương tác cửa chòi/giường trong `TreeHouse.gd` | đúng 3 chỗ quy tắc UI-UX §13.2 |
| Capture | `tools/CaptureBase.gd` (mới, cùng dạng `CapturePuzzles.gd`) + ảnh vào `artifacts/` | VerifyGame domain `base` là `tools/verify/CheckBase.gd` của AR7 — việc SWE, không phải UI |
| UiKit | mở rộng `game/life/UiKit.gd`: `CostRow` đã có C10, `RecipeRow` C11, `EmptyState` C13, `ConfirmSheet` C15 | dựng **một lần**, mọi tab dùng lại |

### 9.2 Nghiệm thu từng màn (chạy game thật, bổ sung bảng UI-UX §13.3)

| Màn | Cách kiểm | Đạt khi |
|---|---|---|
| Nâng cấp | thử nâng cấp thiếu đúng 1 vật liệu | nút mờ + "Còn thiếu n <vật liệu>", **không trừ xu** (atomic AC-11.3) |
| Nâng cấp (OK) | đủ → ConfirmSheet → nâng cấp | trừ đúng, hình khối mới mọc, `profile/base` đúng cấp khi load lại (AC-11.5) |
| Xưởng | chế 1 món khi thiếu 1 nguyên liệu, rồi đủ | thiếu: không trừ gì; đủ: trừ đúng/thêm đúng/toast đúng |
| Trưng bày | chọn mục, xoá mục khỏi album (giả lập E4), mở lại tab | ô giữ hình cũ + toast lý do, không trắng ô, không crash |
| Trưng bày (rỗng) | save mới chưa gặp gì | 3 ô trống + gợi ý, không crash (AC-13.4) |
| Giường | ngủ 1 đêm ở căn cứ + 1 đêm ở nhà | 2 log giống hệt nhau (toast nguyên văn, clock 6:00, save) |
| Bản đồ kho báu | cấp 3 → không thấy; lên cấp 4 → mở | 3 ghim; mở 1 hòm → ghim biến mất ngay, không quá 3 (AC-14.2/14.3) |
| Mini-game (mỗi kind) | chơi 1 ván **bằng chạm** (`--touch-controls`) | chỉ nguyên thuỷ của kind đó là đủ để thắng; sai → khoá 60 s + đề khác |
| Mini-game (thiếu bậc) | hòm Quý trỏ kind chưa có bậc quy | "Hòm này kẹt rồi", không hiện đề Thường (E8) |
| Bàn phím BasePanel | Tab/Enter/Esc toàn panel | focus nhìn thấy, không thoát ra HUD sau lưng |

### 9.3 Tôi trả PR ngay (bổ sung UI-UX §13.5)

- Tủ trưng bày cache tên/ảnh riêng thay vì đọc Album, hoặc lưu bản sao mục vào `profile/crafts`.
- Giường căn cứ có chuỗi ngủ/handler riêng thay vì gọi luồng `Home.gd`.
- Bản đồ kho báu sinh ghim trong UI thay vì đọc `treasure_spots`.
- Mini-game nào cần > 1 nguyên thuỷ để hoàn thành (kéo mà phải kèm nút phụ), hoặc có đường input riêng cho desktop.
- Nút < 88 px trên touch trong bất kỳ màn nào của tài liệu này.
- Panel/BasePanel không đăng ký `_ui_menu_active()`.

---

## 10. Chưa kiểm chứng (nói thẳng)

- **Chưa xem render thật** — đây là thiết kế trên giấy; BasePanel/overlay ghim chưa từng dựng node. Lần capture đầu (`tools/CaptureBase.gd`) phải đối chiếu lại bố cục 1080×624 + 3 cột trước khi nói "đúng thiết kế" (ràng buộc SOUL: không nói "đã chạy đúng" khi chưa thấy render).
- **Số dp là tính** theo scale 0.5 (UI-UX §14 đã nói), chưa đo trên máy 20:9 thật.
- **Tên 5 mức và silhouette từng cấp** — tên đã chốt bởi @ProductSpec, xem **§10.1**; UI không hardcode tên cấp, đọc từ data.
- **Vùng dữ liệu chưa tồn tại** (`base.json`, `crafts.json`, `treasure_spots`, 8 kind): mọi id/trường nêu ở đây khớp AR1/AR2 — nếu SWE đặt tên khác khi implement thì đổi **bên này theo code thật**, không ngược.
- **Gợi ý "nơi lấy vật liệu"** (bờ suối/bãi phế liệu…) là phỏng theo lore hiện có; chốt lại từ `hints.json` khi có.

### 10.1 Erratum v1.1 — Chốt tên 5 cấp căn cứ (16/11/2026, @ProductSpec)

> `base.json` ở G1 đang dùng "Chòi cá sàn / Nhà cá sàn / Biệt thự cá sàn". "Cá sàn" **không phải cá nào trong game** (album cá: rô đồng, diếc, trê, chép, lóc, bống, thia, linh) và không phải từ chuẩn cho công trình — đọc như lỗi trộn "nhà sàn" với "cá". Chốt lại:

| Cấp | Tên chốt | So với `base.json` G1 |
|---|---|---|
| 1 | Chòi lá | giữ |
| 2 | Chòi câu cá | đổi (cũ: "Chòi cá sàn") |
| 3 | Nhà sàn | đổi (cũ: "Nhà cá sàn") |
| 4 | Nhà gác lửng | giữ |
| 5 | Biệt thự ven sông | đổi (cũ: "Biệt thự cá sàn") |

- Tên khớp silhouette §3 (cấp 2 = có sàn + xưởng; cấp 3 = tủ + giường; cấp 5 = chòi 2 mái + bồn nước) và giọng văn game ("một tấm ván và ước mơ").
- SWE áp vào `assets/data/base.json` ở gói sau — data-only, `AC-11.7` vẫn phải xanh (name không rỗng); UI đọc tên từ data nên không file UI nào phải đổi theo.

---

## 11. Changelog

- **v1.1 — 16/11/2026 (@ProductSpec):** erratum §10.1 — chốt tên 5 cấp căn cứ: giữ cấp 1 "Chòi lá" + cấp 4 "Nhà gác lửng", đổi cấp 2 → "Chòi câu cá", cấp 3 → "Nhà sàn", cấp 5 → "Biệt thự ven sông" (lý do: "cá sàn" không phải cá trong game, không phải từ chuẩn công trình). Mock §3.1 cập nhật theo tên chốt. Docs-only, không đụng code/test.
- **v1.0 — 16/11/2026 (@UI-Designer):** bản đầu — luồng BasePanel 3 tab + 2 nút chân, đặc tả Nâng cấp/Xưởng/Trưng bày, giường tái dùng `Home.sleep()` (AR6), bản đồ kho báu 3 ghim overlay `MapPanel`, bảng touch 8 kind + số đo tối thiểu, bảng trạng thái, bàn giao SWE. Docs-only, không đụng code/scene/schema.
