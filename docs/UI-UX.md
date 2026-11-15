# UI-UX — Toàn bộ giao diện người chơi (A→F)

| | |
|---|---|
| **Dự án** | Mùa Hè Năm Ấy — Godot 4.7.2 + GDScript, `D:\game` |
| **Tài liệu** | Thiết kế UI/UX tổng: kiến trúc thông tin, design system, HUD desktop + mobile, chế độ HUD theo hoạt động, màn hình từng phase, trạng thái, accessibility, bàn giao |
| **Phiên bản** | v1.4 — 2026-11-15 (v1.3 cùng ngày; v1.0: 2026-11-14) |
| **Tác giả** | @UI-Designer |
| **Nguồn** | `docs/PRD.md` v2.10 (bản gốc v2.1 — US-01→US-30, AC + §8 edge cases), `docs/TECH-PLAN.md` (§8 UI), `docs/UI-ALBUM.md` (910 dòng — phụ lục B), `docs/superpowers/specs/2026-09-29-gameplay-design.md` (§3, §9, §10) |
| **Đo từ code** | `GameHUD.gd` (923 dòng), `CombatHUD.gd`, `HudRadialLayout.gd`, `game/ui/HudArt.gd`, `game/ui/MapPanel.gd`, `game/quest/JournalPanel.gd` (426 dòng), `game/puzzle/PuzzlePanel.gd`, `game/life/UiKit.gd`, `game/menu/RpgMenuFrame.gd`, `RpgMenuTheme.gd`, `game/cave2/SecretCave.gd`, `game/life/vehicles/Bicycle.gd`, `TouchJoystick.gd`, `AutoQuality.gd`, `project.godot` |
| **Trạng thái** | Thiết kế — **Album/Sổ lưu nghiệm đã triển khai trong code (W1.11–15, `main` @ `7c8f239`)**: `game/ui/AlbumPanel.gd` 6 tab + nút Book trên HUD (`GameHUD.gd:154`) + nút "Mở Album" trong Sổ tay (`7c8f239`); các màn còn lại (Căn cứ, lễ hội…) **chưa dựng scene** (xem §14); HUD chạm (W1.8) đã triển khai — hoàn tác về 15 đĩa |

> Tài liệu này **không** sửa code, không tạo scene, không đổi schema. Mọi con số là **logical px trên canvas 1280×720** trừ khi ghi rõ "ref" (px trên ảnh tham chiếu 1672×940) hoặc "dp" (đơn vị cảm ứng của thiết bị).

**Quan hệ với `UI-ALBUM.md`:** `UI-ALBUM.md` là **phụ lục B** — đặc tả sâu Album 6 tab (5 nhóm + Nhật ký), nhật ký, tổng kết mùa (910 dòng, vẫn hiệu lực). Tài liệu này là **bản tổng**, và là nơi duy nhất chốt: hệ thống điều hướng, design system, HUD desktop/mobile, chế độ HUD theo hoạt động, C/D/E/F. Nếu hai tài liệu lệch nhau về B, **tài liệu này thắng** và tôi sẽ sửa phụ lục.

---

## 0. Bảy quyết định chính

1. **Một cửa vào "Sổ", không có màn hình mồ côi.** Sổ tay (nhiệm vụ) + Album + Nhật ký + Căn cứ + Bản đồ đều mở từ **nút bấm được**: Sổ tay từ nút *Sổ* trên thanh đáy (`SystemChat`, ref 535–1057 × 848–905), **Sổ lưu niệm từ nút Book trên rail trái** (W1.12) **hoặc nút "Mở Album" trong Sổ tay → Bộ sưu tập** (`7c8f239`). Không thêm hotkey toàn cục mới — `J` vẫn bị tranh chấp (xem §1.6).
2. **HUD là lớp thông tin, không phải bảng điều khiển.** Ba vùng cố định: góc trên-trái = *bạn là ai / đang thế nào*, góc trên-phải = *bạn có gì / đi đâu*, đáy = *hai ngón tay*. Không widget nào được sinh ra ngoài ba vùng này.
3. **Mỗi hoạt động là một "chế độ HUD", không phải một cụm nút mới.** Đi xe, lượn diều, chèo thuyền, vào hang, mở hòm, lễ hội — mỗi cái bật/tắt một *mode* có đúng một dòng trạng thái + một hành động thoát. Tổng cộng 9 mode (§6), không phải 9 bộ nút.
4. **Chạm trước, phím sau.** Mỗi hành động phải có đường chạm; phím chỉ là tắt cho người chơi PC. Bảng kiểm parity ở §5.3 — Nhảy và E đã có nút 88 px từ W1.8; còn thiếu đường chạm cho **đèn pin (`F`)** và **đổi dụng cụ (`1`/`2`)**.
5. **Hai "thế giới" màu, không thêm màu thứ ba.** HUD = kính tối trên cảnh; Sổ/Bản đồ/Album = giấy. Lý do và số đo ở §1.3. Không có gradient mới, không có accent mới.
6. **Không chặn người chơi bằng UI.** Mọi trạng thái "không làm được" phải nói **thiếu gì + lấy ở đâu**, và luôn có một nút thoát. UI không bao giờ là ngõ cụt.
7. **UI không ghi state.** UI gọi action → action trả `events` (`grant/spend/put/flag/unlock/toast`) → UI vẽ lại từ state + hiện toast. Đây là contract của `Events.gd` (8 loại event) và là điều kiện để @Architect không trả PR về.

---

## 1. Ràng buộc thật đọc từ repo

### 1.1 Canvas và cái "responsive" thật của game này

| Hạng mục | Giá trị thật | Nguồn |
|---|---|---|
| Canvas logic | **1280 × 720** | `project.godot:22-23` |
| Cửa sổ mặc định | 1920 × 1080 (scale 1.5) | `project.godot:24-25` |
| Stretch | `canvas_items` | `project.godot:26` |
| Stretch aspect | **không khai báo** → mặc định `keep` (viền đen hai bên) | `project.godot` |
| Hướng Android | landscape (4) | `project.godot:27` |
| Ảnh tham chiếu HUD | 1672 × 940, hệ số `K = 1280/1672 = 0.76555` | `game/ui/HudArt.gd:10-12` |
| Chiều cao canvas suy ra | `940 × K = 719.6` (làm tròn 720) | `HudArt.gd:12` |

**Hệ quả 1:** UI **không reflow theo chiều rộng**. Nó luôn vẽ trên 1280×720 rồi scale. "Responsive" ở game này nghĩa là: (a) vừa khít 1280×720, (b) chịu được letterbox, (c) **đủ to để chạm trên điện thoại thật** — và (c) đang là chỗ hỏng, xem §1.2.

**Hệ quả 2:** quy tắc "responsive từ 360px" áp vào đây thành **"điện thoại nằm ngang, cao 360 dp"** — đó là màn hình nhỏ nhất phải chơi được (1080×2400 @3x).

### 1.2 Bài toán scale trên điện thoại — phát hiện quan trọng nhất của tài liệu này

Với `stretch aspect = keep`, canvas khớp theo **chiều cao**:

```
scale = min(screen_w / 1280, screen_h / 720)
```

| Thiết bị (landscape) | dp | scale (dp/px) | 1 logical px = | 42 px = | 58 px = | 88 px = |
|---|---|---|---|---|---|---|
| Điện thoại 20:9 (1080×2400 @3x) | 800 × 360 | **0.500** | 0.5 dp | **21 dp** ✗ | 29 dp ✗ | 44 dp ✓ |
| Điện thoại 16:9 (1080×1920 @3x) | 640 × 360 | 0.500 | 0.5 dp | 21 dp ✗ | 29 dp ✗ | 44 dp ✓ |
| Máy tính bảng 16:10 | 1280 × 800 | 1.111 | 1.11 dp | 47 dp ✓ | 64 dp ✓ | 98 dp ✓ |
| Laptop 1366×768 | 1366 × 768 | 1.067 | 1.07 dp | 45 dp ✓ | 62 dp ✓ | 94 dp ✓ |
| Desktop 1920×1080 | 1920 × 1080 | 1.500 | 1.5 dp | 63 dp ✓ | 87 dp ✓ | 132 dp ✓ |

Ngưỡng chạm tối thiểu phổ quát là **44 dp** (Apple HIG) / **48 dp** (Material). Trên điện thoại, ngưỡng đó = **88–96 logical px**.

**Kết luận đo được:** các nút cảm ứng hiện tại **nhỏ hơn ngưỡng 2 lần** trên điện thoại:

| Thành phần | Hiện tại | Trên điện thoại | Đạt? |
|---|---|---|---|
| Nút rail bản đồ | 42 px (`MapPanel.gd:36`) | 21 dp | ✗ |
| Nút icon HUD | 44 px (`GameHUD.gd:520` vùng) | 22 dp | ✗ |
| Ô hotbar kỹ năng | 58 px (`CombatHUD.gd:26`) | 29 dp | ✗ |
| Nút hành động (Nhảy/Chạy/Né) | 60 px (`HudRadialLayout.gd:9`) | 30 dp | ✗ |
| Joystick | 164 px đường kính (`JOY_R 82`) | 82 dp | ✓ |
| Orb đánh thường | 112 px (`ATTACK`) | 56 dp | ✓ |
| Vòng kỹ năng trong (dải 64→124) | dải 30 dp | 30 dp | ✗ (mỏng) |
| Thanh đáy (Sổ/Túi/Pause) | cao 43.6 px, nút ~34 px | 17 dp | ✗ |

**Không sửa được bằng `aspect = expand`**: đổi sang `expand` chỉ bỏ viền đen, **không đổi dp/px** (vẫn khớp chiều cao 720). Muốn nút đạt 44 dp thì phải *tăng kích thước logic của nút*, không phải tăng canvas.

**Đề xuất (mặc định, không cần đổi `project.godot`):** thêm `TOUCH_SCALE = 2.0` **chỉ cho vùng điều khiển** khi `AutoQuality.is_touch_needed()`:

- Nút rail + icon + nút hành động: 42–60 → **88 px** (44 dp), đặt lại theo mép, không phóng to chữ.
- Hotbar: xem §5.3 — trên chạm hiện **đủ 15 đĩa 90 px** quanh orb (2 vòng cung); cả 15 chiêu bấm được ngay một chạm, bàn phím ẩn cả vòng (hoàn tác phương án A 15/11/2026 theo yêu cầu Thuong). Mọi đĩa ≥ 88 px = 44 dp → **đạt**.
- Thanh đáy: cao 43.6 → **64 px**, nút 56 px, nhấc lên khỏi vùng gesture.
- Chữ HUD **không** phóng: 14 px → 7 dp là không đọc được, nhưng phóng chữ làm vỡ bố cục; thay vào đó thông tin quan trọng chuyển sang dạng **biểu tượng + số to** (16–20 px) khi ở touch mode.

Đây là thay đổi UI thuần, không đụng gameplay, chạm `MapPanel` + `CombatHUD` + `GameHUD` + `HudRadialLayout` (**4 file**) — nằm ngoài câu "chỉ thêm nút mở Album/Căn cứ" trong PRD §5.7; @Architect đã xác nhận, việc này thành **W1.8 + AC-03B.5** trong PRD v2.3.

### 1.3 Hai thế giới màu (đã có, không tạo mới)

**HUD = kính tối.** Token thật trong `GameHUD.gd:7-23`:

| Token | Giá trị | Dùng |
|---|---|---|
| `INK` | `#f5f7f2` | chữ chính trên kính |
| `MUTED` | `#f5f7f2` @62% | chữ phụ, nhãn |
| `GLASS` | `#090b0b` @46% | nền panel nhỏ |
| `GLASS_HOVER` | `#141a1a` @62% | nền khi hover/chọn |
| `EDGE` | trắng @14% | viền 1 px |
| `ACCENT` | `#edcc8c` | nhấn (vàng nhạt) |
| `PANEL_BG` | `#060808` @58% | nền menu |
| `BAR_COLOUR` | `#0e303b` @72% | thanh đáy |
| `PILL_COLOUR` | `#053047` @55% | viên xu/trái |

**Sổ/Bản đồ/Album = giấy.** Token thật trong `RpgMenuFrame.gd:14-38` + `RpgMenuTheme.gd:4-7`:

| Token | Giá trị | Dùng |
|---|---|---|
| `DARK` | `#21180f` | nền ngoài khung |
| `PAPER` | `#b79860` | mặt giấy |
| `BAND` | `#49311a` | dải đầu/cuối (66 / 70 px) |
| `GILT` | `#caa254` | viền kép |
| `CREAM` | `#f4e6c7` | chữ trên dải tối |
| `GOLD` | `#d7ae5f` | nhấn **trên nền tối** |
| `MUTED` | `#b6aa94` | chữ phụ **trên nền tối** |
| Bản đồ | giấy sáng `#faf5e6` + mực `#29211a` | `MapPanel.gd:21-22` |

**Vì sao không trộn:** `GOLD` trên `PAPER` chỉ đạt ~1.3:1 và `MUTED` trên `PAPER` ~1.2:1 — không đọc được. Nên trên giấy chỉ có 2 màu chữ (mực `#2b2016` 6.3:1 và mực nhạt `#422e1d` 5.0:1 — đo bằng công thức WCAG, làm tròn), phân cấp bằng **cỡ + độ đậm**, như bút mực thật. Chi tiết đầy đủ: `UI-ALBUM.md` §2.

### 1.4 Pattern panel đang có — dùng lại, không phát minh

`JournalPanel`, `MapPanel`, `PuzzlePanel` đều: `extends Control` → `PRESET_FULL_RECT` → `process_mode = ALWAYS` → `get_tree().paused = true` → `signal closed` → `queue_free()`. **Không panel nào là `.tscn`.** Chúng dựng Control bằng code.

| Panel | Kích thước thật | Ghi chú |
|---|---|---|
| Menu (Esc) | khung 1080×624, nav 190 px | 4 mục: Sổ tay / Túi đồ / Cài đặt / Kỹ năng (`GameHUD.gd:586`) |
| Sổ tay | khung giấy, 3 tab: Đang làm / Đã xong / Bộ sưu tập | `JournalPanel.gd:25` |
| Bản đồ | full-rect giấy sáng, rail phải 42 px, lề 22 px | `MapPanel.gd:36-37` |
| Hòm/mini-game | dim full-rect + panel **rộng tối thiểu 720**, gợi ý 660, dòng trạng thái 660×26 | `PuzzlePanel.gd:63,92,102` |
| Album (đề xuất) | khung giấy 1120×648 | `UI-ALBUM.md` §4 |

→ Mọi màn hình mới trong tài liệu này theo đúng pattern trên: **script dựng Control, không `.tscn`**, trừ khi @Architect chốt khác.

### 1.5 Contract sự kiện — UI chỉ vẽ lại

`Events.gd` có 8 loại: `grant`, `spend`, `unlock`, `flag`, `add`, `put`, `toast`, `custom`. Thực tế 25+ chỗ đang dùng `Events.toast()` (nhặt vật liệu, mua bán, nhận nhiệm vụ, mở hòm, nghỉ trại…).

**Quy tắc UI rút ra:**

| Việc | Đúng | Sai (bị trả PR) |
|---|---|---|
| Hiện "đã ghi vào bộ sưu tập" | action trả `Events.toast(...)`, HUD hiện | UI tự gọi `toast_label.text = ...` |
| Trừ xu khi nâng cấp | action trả `Events.spend("xu", …)`, UI vẽ lại từ state | UI trừ `inventory.coins` |
| Khoá nút "Nâng cấp" | UI đọc state, disable + lý do | UI tự chặn bằng cờ riêng |
| Hiện số vật liệu | đọc `profile/materials` qua DataStore | UI cache riêng |

### 1.6 Bàn phím đã kín — và `J` đang tranh chấp

Phím đang dùng: `W A S D`, `Space`, `Shift`, `Ctrl/C`, `E`, `F`, `N`, `V`, `Q`, `K`, `R`, `H`, `G`, `B`, `Z`, `Y`, `J`, `L`, `U`, `P`, `M`, `T`, `1`, `2`, `Esc`, `F11`.

**`J` là ca tranh chấp thật** (`GameHUD.gd:855-858`): sau khi học *Bước Nhảy Sao* (`skills.rank("star_leap") > 0`), `J` thành chiêu, **`Shift+J`** mới mở Sổ. Nghĩa là: người chơi mới mở Sổ bằng `J`, người chơi cũ phải nhớ `Shift+J` — cùng một cửa, hai cách, không ai báo.

→ **Quyết định (cập nhật 15/11 theo code W1.12 + `7c8f239`):**
- **Sổ tay giữ nguyên:** nút *Sổ* trên thanh đáy là cửa chính; `J` mở (nhường cho *Bước Nhảy Sao* sau khi học — khi đó `Shift+J`), `J`/`Esc` đóng. Không thêm phím mới, không sửa ánh xạ `J`.
- **Sổ lưu niệm có 2 cửa:** (1) **nút Book** (icon `book-open`, hint "Sổ lưu niệm — Album") trên **rail trái, ngay dưới nút Bản đồ** — `GameHUD.gd:154`, 46×46 tại (17, 338), một chạm từ HUD; (2) **nút "Mở Album"** cuối tab Bộ sưu tập của Sổ tay (`7c8f239` — đóng Sổ tay rồi mở Album, không chồng 2 panel). `J`/`Esc` **đóng** panel đang mở; `J` **không mở** được Album (chỉ mở Sổ tay). Trong Album: `←/→` chuyển tab, `Esc`/`J` đóng. Thiết kế cũ "Album không dùng phím chữ, một cửa qua Sổ tay, không nút HUD mới" không theo code: Book button dựng trước (W1.12), nút Sổ tay → Mở Album dựng sau (`7c8f239`).

---

## 2. Kiến trúc thông tin: Sổ là nhà

```mermaid
graph TD
  W[Thế giới] -->|nút Sổ trên thanh đáy<br/>hoặc Shift+J| S[SỔ]
  W -->|Esc| M[Menu: Túi đồ · Cài đặt · Kỹ năng]
  W -->|nút Bản đồ| P[Bản đồ giấy]
  W -->|nút Book trên rail trái| A[ALBUM: 6 tab — 5 nhóm + Nhật ký]
  W -->|E ở cửa chòi| B[Căn cứ]
  W -->|E ở hòm| Z[Mini-game]
  S --> T1[Nhiệm vụ: Đang làm]
  S --> T2[Nhiệm vụ: Đã xong]
  S --> T3[Bộ sưu tập → nút Mở Album]
  T3 --> A
  B --> B1[Nâng cấp 5 cấp]
  B --> B2[Xưởng chế]
  B --> B3[Tủ trưng bày → chọn từ Album]
  B --> B4[Ngủ / Bản đồ kho báu]
  A -.trưng bày.- B3
  M -->|Túi đồ| I[Vật phẩm · vật liệu · công thức]
  M -->|Kỹ năng| K[Cây kỹ năng]
```

**Ba quy tắc điều hướng:**

1. **Không có màn hình nào chỉ mở được bằng phím.** Mỗi đích trong sơ đồ trên đều có ít nhất một nút bấm/chạm được.
2. **Đóng là quay về đúng chỗ đã mở.** Sổ mở từ thanh đáy → đóng về game. Album mở từ nút Book → `Esc`/`J` đóng về game; Album mở từ Sổ tay → đóng Sổ tay trước rồi mở Album (`7c8f239`, không chồng 2 panel). Căn cứ mở từ cửa chòi → đóng về game tại cửa.
3. **Chỉ một lớp modal tại một thời điểm.** `SceneRebuilder._ui_menu_active()` phải biết mọi panel mới; thiếu một cái là game coi như "đang chơi" và người chơi bị bắn trong lúc đọc sổ.

**Cửa vào Album (thực tế, `7c8f239`):** **2 cửa** — (1) **nút Book trên rail trái** (`GameHUD.gd:154` — `album_button`, icon `book-open`, 46×46 tại (17, 338), dưới nút Bản đồ, dựng W1.12); (2) **Sổ tay → tab Bộ sưu tập → nút "Mở Album"** cuối danh sách vật liệu (`7c8f239`, thay dòng "Sắp có: …"; đóng Sổ tay rồi mở Album). Mở panel gọi `album_tem_sync` (tem dẫn xuất). Quyết định cũ "một cửa, không nút HUD mới" đã bị code vượt ở cả 2 đầu — ghi nhận theo sự thật.

---

## 3. Design system

### 3.1 Token — không thêm màu

Dùng nguyên §1.3. Bảng dưới chỉ bổ sung **màu ngữ nghĩa** cho trạng thái, tất cả đều là biến thể của token có sẵn:

| Trạng thái | Màu | Trên nền | Ghi chú |
|---|---|---|---|
| Thành công | `#6fcf5a` (đã có trong `rarity.json` bậc `tot`) | kính tối / giấy | chỉ dùng cho **icon + chữ**, không tô nền |
| Cảnh báo (thiếu, sắp hết) | `ACCENT #edcc8c` | kính tối | chữ "còn 1" |
| Lỗi / không làm được | `#d24a3f` | kính tối | chỉ icon + 1 dòng chữ; **không** dùng cho cả panel |
| Đã khoá | `MUTED` 62% | kính tối | + ổ khoá + lý do |
| Bậc hiếm | `#6fcf5a` `#4aa3ff` `#b36bff` `#ffc933` | mọi nền | **chỉ chấm 6 px / ru-băng**, không bao giờ là chữ |

**Không dùng màu làm tín hiệu duy nhất.** Mọi trạng thái đều kèm chữ hoặc hình (✓/!/ổ khoá) — vì 8% nam giới mù màu đỏ-lục và vì màn hình ngoài trời.

### 3.2 Chữ — thang có thật trong code

| Vai trò | Font | Size | Nguồn |
|---|---|---|---|
| Số đếm HUD | Segoe UI 600 | 16 | `GameHUD.gd:218` |
| Toast | Segoe UI 500 | 15 | `GameHUD.gd:364` |
| Prompt "E · …" | Segoe UI 500 | 14 | `GameHUD.gd:369` |
| Dòng hệ thống (thanh đáy) | Segoe UI 400 | 14 | `GameHUD.gd:351` |
| Nhãn hoạt động (ná, sơn) | Segoe UI 600 | 20 | `ArcheryRange.gd:439` |
| Tiêu đề menu | Baloo2 700 | 26–29 | `GameHUD.gd:552,614` |
| Nhãn tab Sổ | Segoe UI | 15–16 | `JournalPanel.gd` |
| Tiêu đề khung Album | Baloo2 700 | 30 | `UI-ALBUM.md` §2.2 |
| Chữ trên giấy | Segoe UI | 15 / 12 | `UI-ALBUM.md` §2.2 |

**Quy tắc:** không quá **3 cỡ chữ** trong một màn hình. Trên giấy phân cấp bằng cỡ + đậm (không màu); trên kính phân cấp bằng alpha (100% / 62%).

### 3.3 Khoảng cách & bán kính — lấy từ code, không bịa

| Token | Giá trị | Nguồn |
|---|---|---|
| `GAP` (mép màn hình, cụm dưới) | **96** = 48 dp ở scale 0.5 — cùng giá trị `TOUCH_EDGE` của joystick (`330ce43`) | `GameHUD.gd:27` |
| `ACTION_STEP` (Nhảy ↔ E) | 104 (cặp vẫn yên trong miệng cung sau khi nhấc) | `GameHUD.gd:32` |
| `EDGE` vòng chiêu (mép phải/dưới) | 50 (nhấc cả cung 38 px theo đường chéo để miệng cung vẫn chứa cặp nút, không chạm đĩa/orb) | `CombatHUD.gd:23` |
| `PAD` (cụm góc trên) | 14 | `GameHUD.gd:26` |
| `MARGIN` (rail bản đồ) | 22 | `MapPanel.gd:37` |
| Nhịp trong panel | 6 / 8 / 10 / 12 / 14 / 20 | `_menu_group`, `UiKit`, `PuzzlePanel` |
| Bán kính | 8 (toast), 13 (thanh đáy), 16 (khung menu), 18 (panel nội dung) | `GameHUD.gd:330,362,565,609` |
| Lề trong `MenuFrame` | 24 ngang / 18 dọc | `RpgMenuFrame.gd:5-9` |

> **Thiết kế lại cụm góc dưới-phải (15/11, R1 của Sếp):** mọi hằng `GAP`/`EDGE`/`RINGS` của vòng chiêu sẽ đổi theo **`docs/UI-HUD-CORNER.md`** — lattice tổ ong 4 hàng bám góc, mặt đĩa 64 px (orb 80), vùng chạm ẩn 88 px, Nhảy/E chuyển cột cạnh trái cụm. Bảng ở mục này phản ánh **code hiện tại**; khi SWE implement xong, đồng bộ lại theo UI-HUD-CORNER §2.
| Dải đầu/cuối khung giấy | 66 / 70 | `RpgMenuFrame.gd:30-31` |

### 3.4 Khoảng cách chạm (bảng quyết định)

| Vùng | Chuột/phím | Chạm (điện thoại) |
|---|---|---|
| Nút sơ cấp | 42–44 px | **88 px** |
| Nút phụ (đóng, đóng tab) | 32 px | **72 px** |
| Ô lưới Album | 190×182 | **không đổi** (cuộn dọc, mỗi hàng 2 ô) |
| Khoảng cách 2 nút kề | ≥ 6 px | **≥ 16 px** |
| Ngưỡng tap vs kéo | 14 px / 600 ms | **26 px** / 600 ms (`MapPanel.gd:40-42`) |
| Vùng an toàn đáy (gesture bar) | 0 | **48 px** inset |
| Vùng an toàn tai/notch (landscape) | 0 | **40 px** inset trái/phải |

### 3.5 Bộ thành phần (component inventory)

Mỗi thành phần: trạng thái bắt buộc + kích thước + hành vi focus. Đây là danh sách @SWE-Builder phải dựng **một lần**, dùng lại cho mọi màn hình.

| # | Thành phần | Dùng ở | Trạng thái | Kích thước |
|---|---|---|---|---|
| C1 | `Glass` panel | HUD, toast, prompt | thường | bán kính 8, pad 12×8 |
| C2 | `MenuFrame` (giấy) | Sổ, Album, Căn cứ, Tổng kết | thường | 1120×648 (Album), 1080×624 (Menu) |
| C3 | `TabRail` dọc | Album, Căn cứ | chọn / thường / khoá / có-chấm-mới | mục 48 px, chạm 88 px |
| C4 | `CounterPill` | xu, trái | thường | 183×30 (ref 239×39) |
| C5 | `PromptLine` | "E · …", "F · bật đèn" | thường / khoá | 1 dòng, 22 px cao, wrap |
| C6 | `Toast` | mọi phản hồi | vào/giữ/ra | pad 14×6, 1–2 dòng |
| C7 | `RailButton` | trophy/people/pin | thường / hover / nhấn / tắt | 42 → 88 px (touch) |
| C8 | `RadialDisc` | 15 chiêu | sẵn / hồi / khoá / thiếu nội lực | orb 112, đĩa 90 (nút "…" đã xoá 15/11 khi hoàn tác phương án A) |
| C9 | `AlbumCard` | Album | đã gặp / chưa gặp / mới / đang chọn | 190×182 |
| C10 | `CostRow` | Căn cứ, chợ tem | đủ / thiếu / tối đa | 1 dòng, 2 cột số |
| C11 | `RecipeRow` | Xưởng chế | chế được / thiếu / khoá cấp | 1 dòng + 3 chip |
| C12 | `ProgressRing` | diều (độ cao), thuyền (bờ) | thường / cảnh báo | 64 px |
| C13 | `EmptyState` | mọi lưới | rỗng + gợi ý + 1 hành động | icon 48 + 2 dòng |
| C14 | `ErrorBanner` | save hỏng, data lỗi | 1 dòng + "Thử lại" | cao 48 |
| C15 | `ConfirmSheet` | nâng cấp, ngủ, xoá ảnh | huỷ / xác nhận | 480×200 |
| C16 | `ModeChip` | chế độ HUD | bật/tắt | 1 dòng giữa-trên |
| C17 | `ChainPips` | Hòm Huyền thoại | 0/3 … 3/3 | 3 chấm 10 px |

---

## 4. HUD desktop — bản đồ vùng

```
1280 × 720 (logical)
┌──────────────────────────────────────────────────────────────────────────────┐
│ (10,10) Status 336×82            ▲ trophy/people/pin (rail trái)   TopRight  │
│  ┌──────────────────────┐        │                              976.8..1280 │
│  │ ♥ ▬▬▬▬  ⚡▬▬▬  ☯▬▬▬   │        │   [gift][shop][bag][bell][menu]         │
│  │ Cấp 7   ✦ 320/500    │        │            ╭──────────────╮              │
│  └──────────────────────┘        │            │ ● 1 240 │ ♥ 87│ (72.7..102) │
│  Nhiệm vụ đang ghim + la bàn     │            ╰──────────────╯              │
│                                                                              │
│                        ┌───────────── feed 420×76 ─────────────┐            │
│                        │  toast (1–2 dòng)                     │  540..616  │
│                        │  E · Mở khóa hòm (Quý)                │            │
│                        └───────────────────────────────────────┘            │
│                                                                              │
│  ╭────────╮                                   ╭──── vòng kỹ năng ────╮      │
│  │  ◎     │  561..687                    radial 280×280             │      │
│  │ joystick│  x29..155                    x990..1270, y430..710     │      │
│  ╰────────╯                             (orb 112 tại 1208,640)      │      │
│        ┌──── thanh đáy 399×44 ────┐                                  │      │
│        │ [Sổ][Túi][⏸] │ dòng hệ thống │  409..809 x, 649..693      │      │
│        └───────────────────────────┘                                  │      │
└──────────────────────────────────────────────────────────────────────────────┘
```

**Vùng chết (không đặt gì):** dải giữa `x 340..975, y 110..430` — đó là tầm nhìn. Chỉ được dùng cho: boss bar (đã có, trên cùng), chip chế độ (§6), và không gì khác.

**Thứ tự z (dưới → trên):**

1. cảnh 3D
2. `CombatHUD` (vitals, orb, đĩa chiêu) — được `move_child(…, 0)` nên nằm dưới HUD
3. HUD tĩnh (status, rail, counter, feed, thanh đáy)
4. `ModeChip` / prompt hoạt động
5. panel modal (Sổ, Album, Căn cứ, Bản đồ, Mini-game)
6. overlay menu (Esc), dim 82%
7. `ConfirmSheet`, `quit_dialog`
8. flash / vignette / fade (toàn màn hình, alpha thấp)

**Ba luật cứng:**

- **Không chồng lên tay.** Bất cứ thứ gì mới phải nằm ngoài `x 29..155` (joystick), `x 990..1270` (vòng chiêu), `y 640..710` (thanh đáy).
- **Prompt chỉ một dòng.** `PromptLine` là chỗ duy nhất nói "bấm gì". Không panel nào tự vẽ prompt riêng.
- **Số liệu luôn ở góc trên-phải.** Xu và trái đã ở đó; mọi thứ đếm được (tem, vật liệu khi cần) dùng cùng viên pill, không tạo quầy mới.

---

## 5. HUD mobile — chạm

### 5.1 Bản đồ ngón tay (landscape, 2 tay)

```
┌───────────────────────────────────────────────────────┐
│  [trạng thái — chỉ đọc, không cần chạm]               │
│                                        [rail phải 88] │
│                                                       │
│              vùng nhìn (không chạm)                   │
│                                                       │
│  ╭──────╮                             ╭─── vòng ───╮ │
│  │ stick│  ngón cái trái              │ orb + 15 đĩa│ │
│  │ 164  │                              │  ngón cái P │ │
│  ╰──────╯                             ╰─────────────╯ │
│         [Sổ] [Túi] [⏸]  ← 56 px, nhấc 48 px lên       │
└───────────────────────────────────────────────────────┘
```

- **Nửa trái = di chuyển**, nửa phải = hành động. Không nút nào bắt tay phải vươn sang trái (và ngược lại) trừ nút *Sổ* ở giữa-đáy.
- **Joystick hiện tại đã đúng** (164 px = 82 dp). Giữ nguyên.
- **Vòng kỹ năng 15 chiêu về đủ 15 đĩa quanh orb (hoàn tác 15/11/2026 theo yêu cầu Thuong).** Bản `7fb15be`: orb đánh thường + 2 vòng cung (inner 5 chiêu bước 52°, outer 9 glyph bước 26°), đĩa 90 px, mọi chiêu bấm được ngay một chạm. Phương án A (`b873abc`) từng giữ 5 chiêu + nút "…" mở trang 9 chiêu, nhưng người chơi chốt giấu chiêu là thao tác vô dụng trong combat — "đưa hub về như cũ".
- Đo thật (`tools/MeasureHudDiscs.gd`, bản 15 đĩa): cụm 490×490 ở góc phải dưới = **26%** canvas — đánh đổi người chơi chấp nhận; Nhảy/E nằm trong miệng cung như `7fb15be`.
- **15/11 tối: Sếp chơi thử và chốt ngược — cụm này "quá to, sắp xếp không thông minh, dư trống trong góc, tràn ra ngoài, che hết màn hình" (R1). Thiết kế thay thế đã chốt số đo trong `docs/UI-HUD-CORNER.md`**: quạt tổ ong bám góc (orb 80 px ngồi ngay góc, 14 đĩa 64 px, vùng chạm ẩn 88 px = 44 dp), bbox còn **387×306 = −50,7% diện tích**, Nhảy/E rời miệng cung sang cột cạnh trái cụm (vẫn 88 px, vẫn ≥ 96 px mép). Chưa code — chờ @SWE-Builder theo UI-HUD-CORNER §7.

> **Chốt 14/11/2026 (@Architect): phương án A — 5 đĩa vòng + nút "…" + trang 9 chiêu, đã làm ở `b873abc` (W1.8d).** *(Hoàn tác 15/11/2026 theo yêu cầu trực tiếp của Thuong khi chơi thử `--touch-controls`: "đưa hub về như cũ ngay" — mọi chiêu phải bấm được ngay một chấm, không thêm thao tác. Mọi đo đạc plan A dưới đây chỉ còn giá trị lịch sử.)* Số đo rect thật (headless): cụm chiêu `x 986..1268, y 426..708` (282×282); nút Nhảy `x 890..978, y 452..540` và nút E `x 890..978, y 560..648` **không chồng** lên (cách 8 px). **Phương án loại:** giữ đủ 15 đĩa 90 px — cụm 490×490 = **26,1%** canvas và đè la bàn nhiệm vụ (`QuestHud` ở `y 295..333`); vòng wedge bán kính cũ — đĩa chỉ 44–50 px (21–24 dp), dưới ngưỡng 88 px.

### 5.2 Vùng an toàn

| Cạnh | Inset | Lý do |
|---|---|---|
| Đáy | 48 px | gesture bar Android / home indicator |
| Trái/phải | 40 px | tai máy, notch khi xoay ngang |
| Trên | 24 px | camera đục lỗ |

Cụm nút sát góc **đã nhấc lên 48 dp cả hai mép** (`330ce43`): đo thật (`tools/MeasureHudDiscs.gd`) — nút Nhảy cách mép phải **96 px** / mép đáy **200 px**, nút E cách **96 px / 96 px**, đĩa gần nhất (Lá chắn) cách cặp nút **6,4 px** — không chồng, không vào vùng gesture. Joystick đã nhấc xong ở W1.8c: `TOUCH_EDGE := 96` = **48 dp** cả trái lẫn đáy (`GameHUD.gd:25`). Thiết kế mới (`UI-HUD-CORNER.md`) giữ nguyên hai ranh này: mặt đĩa ≥ 50 px (25 dp) mép phải/đáy, Nhảy/E ≥ 96 px — chỉ vị trí cặp nút đổi (cột cạnh trái cụm), rule không đổi.

### 5.3 Bảng kiểm parity: mọi hành động có đường chạm?

| Hành động | Phím | Đường chạm hiện tại | Kết luận |
|---|---|---|---|
| Đi | `WASD` | joystick | ✅ |
| Chạy | `Shift` | đẩy joystick tới vành (`TouchJoystick.gd:96-99`) | ✅ |
| **Nhảy** | `Space` | **nút Nhảy 88 px** trong miệng cung, chỉ hiện ở touch (`7fb15be`) | ✅ |
| Né/Lướt | `Ctrl`/`C` | đĩa `Lướt` | ✅ |
| 15 chiêu | `Q K C R H G B Z Y J L U P M` + Quạt | đủ 15 đĩa 2 vòng cung quanh orb | ✅ một vòng, không trùng |
| Tương tác | `E` | **nút E 88 px** trong miệng cung, chỉ hiện khi `PromptLine` có nội dung | ✅ |
| Bật đèn pin | `F` | ? | ❌ **chưa có nút** |
| Đổi dụng cụ | `1`/`2` | ? | ❌ **chưa có nút** |
| Sổ | `Shift+J` / nút | nút *Sổ* thanh đáy | ✅ |
| Túi đồ | nút | nút *Túi* | ✅ |
| Menu | `Esc` | nút ⏸ | ✅ |
| Bản đồ | nút | nút *pin* rail trái | ✅ |
| Ngày/đêm | nút | nút mặt trời | ✅ |

**Ba lỗ hổng thật — đã vá ở W1.8 (`7fb15be`, `b873abc`):**

1. **Không nhảy được trên điện thoại.** Đã làm ở `b873abc`: bật `action_cluster` **chỉ trên touch**, chỉ giữ nút **Nhảy 88 px** (bỏ Chạy/Né vì đã có joystick-vành và đĩa chiêu). Vị trí sau hoàn tác 15/11/2026: trong miệng cung chiêu, sát góc phải dưới (`7fb15be`).
2. **Không có nút Tương tác `E`.** Đây là nút dùng nhiều nhất trong game (mở hòm, nói chuyện, lên xe, mở cửa). Nút **E 88 px** trong miệng cung, ngay trên thanh đáy, hiện **chỉ khi** `PromptLine` đang có nội dung — tức là nút xuất hiện đúng lúc dùng được, không chiếm chỗ.
3. **Hotbar trên touch — hoàn tác 15/11/2026 theo yêu cầu Thuong: đủ 15 đĩa quanh orb như `7fb15be`.** `hotbar` (`CombatHUD.gd`, tên `RadialSkills`) **chính là** vòng chiêu — không có hàng 15 ô riêng, nên ẩn cả vòng là mobile mất 15 chiêu (13 test `test_skill_hud_access` đỏ). Bản hiện tại: 2 vòng cung 15 đĩa 90 px, mọi chiêu bấm được ngay một chạm, bàn phím ẩn cả vòng; nút "…" + trang 9 chiêu đã xoá. *(Phương án A `b873abc` từng chốt 14/11 vì cụm 15 đĩa phủ 26,1% canvas — người chơi chấp nhận đánh đổi đó: "trong lúc chơi đòi hỏi nhanh nhẹn, giấu hub là vô dụng".)*

### 5.4 Cử chỉ

| Cử chỉ | Dùng cho | Ngưỡng |
|---|---|---|
| Tap | chọn, mở | < 26 px di chuyển, < 600 ms |
| Kéo | xoay camera, pan bản đồ, kéo khối mini-game | > 26 px |
| Giữ | xem nhanh tên vật phẩm (thay tooltip) | > 600 ms |
| Chạm 2 lần | phóng to bản đồ | 2 tap < 300 ms |
| **Không dùng** | vuốt 3 ngón, lắc máy, xoay máy | — |

**Tooltip không tồn tại trên chạm.** Mọi thông tin đang nằm trong `tooltip_text` (xu, trái, nút) phải có đường khác: chạm giữ hiện một dòng, hoặc nhãn thường trực.

### 5.5 Chữ trên điện thoại

14 px → 7 dp là **dưới ngưỡng đọc** (tối thiểu 11 dp). Vì canvas không reflow, lựa chọn duy nhất là **tăng size logic trên touch**:

| Loại chữ | Desktop | Touch |
|---|---|---|
| Prompt | 14 | 20 (10 dp) |
| Toast | 15 | 20 |
| Số đếm | 16 | 22 |
| Nhãn phụ | 11–13 | 16 (8 dp — chỉ dùng cho thứ không quan trọng) |

Và **cắt chữ**: prompt tối đa 2 dòng × 26 ký tự trên touch, không phải 1 dòng dài.

---

## 6. Chế độ HUD theo hoạt động

Một state machine duy nhất, không phải 9 hệ thống:

```mermaid
stateDiagram-v2
  [*] --> DiBo
  DiBo --> XeDap: E · lên xe
  DiBo --> Thuyen: E · xuống thuyền
  DiBo --> DieuLuon: E ở đỉnh có gió
  DiBo --> MayBay: chiêu Cân đẩu vân
  DiBo --> TrongHang: qua cửa thác
  DiBo --> MiniGame: E · mở hòm
  DiBo --> CanCu: E · cửa chòi
  DiBo --> LeHoi: vào ngày 29–35
  XeDap --> DiBo: E · xuống xe / ngã
  Thuyen --> DiBo: vào bờ / lật
  DieuLuon --> DiBo: chạm đất / hết độ cao
  MayBay --> DiBo: hạ cánh / hết nội lực
  TrongHang --> DiBo: ra cửa / về trại
  MiniGame --> DiBo: giải xong / Esc
  CanCu --> DiBo: đóng sổ
  LeHoi --> DiBo: rời hoạt động
```

**Luật chung cho mọi mode:**

- Vào mode: **một** `ModeChip` giữa-trên (dưới nhiệm vụ), cao 26 px, chữ 15. Không panel.
- Trong mode: `PromptLine` chỉ hiện **hành động thoát** và hành động đặc thù của mode.
- Ra mode: chip tắt trong 120 ms, không toast trừ khi có hậu quả (ngã, lật, thưởng).
- **Không mode nào khoá Sổ/Túi/Menu** trừ khi đang trong mini-game hoặc hội thoại (đúng AC-06.6).

### 6.1 Xe đạp (E — W5.1)

| | |
|---|---|
| Vào | `PromptLine`: "E · Lên xe". Ở gần xe, bán kính 1.5 m (`Bicycle.gd:36`) |
| Chip | "Xe đạp · 12 km/h" — cập nhật 5 Hz, không mỗi frame |
| Đặc thù | Thể lực đã có trong status panel → **không** thêm thanh mới. Chỉ thêm 1 dòng nhỏ dưới chip khi thể lực < 20%: "Mệt — xuống dắt" |
| Ngã | Toast "Ngã! Xe dựng bên đường." + rung 120 ms (nếu có haptics) |
| Ra | `E` · Xuống xe, hoặc ngã tự động |
| Touch | Nút `E` 88 px hiện cùng prompt; joystick giữ nguyên; kéo joystick = lái |

### 6.2 Diều lượn (E ở đỉnh — W5.2)

| | |
|---|---|
| Vào | Chỉ khi **có gió**. Không gió: prompt đổi thành "Chờ gió — thử lại sau" + đồng hồ nhỏ, **không** nút bấm được (E26) |
| Chip | "Diều · 42 m" + **mũi tên gió** 16 px cạnh chip (AC-23.1) |
| Đặc thù | `ProgressRing` 64 px góc dưới-phải-trên vòng chiêu: độ cao (xanh → vàng < 30 m → đỏ < 10 m). Không hiện số to, chỉ vòng + số trong vòng |
| Hạ cánh | Chạm đất: không toast (bình thường). Xuống nước: "Ướt rồi — về bờ" |
| Thoát giữa chừng | `Esc` **không** đóng game: hiện `ConfirmSheet` "Xuống an toàn? (về điểm gần nhất)". Đây là ngoại lệ duy nhất của `Esc` (AC-23.4) |
| Touch | Nút "Xuống" 88 px cố định góc trên-phải dưới rail, luôn bấm được |

### 6.3 Thuyền thúng (E — W5.3)

| | |
|---|---|
| Vào | Chỉ trên nước. Trên cạn: "Cần xuống gần nước" |
| Chip | "Thuyền · cách bờ 18 m" — khoảng cách là thứ duy nhất người chơi cần |
| Đặc thù | **Nút "Về bờ" luôn hiện** (AC-24.4) — 88 px, góc dưới-trái trên joystick, không bao giờ disable |
| Lật | Dim 400 ms + toast "Sóng lớn — thuyền lật. Đã về bờ." + thuyền hồi sau 1 ngày (E28) |
| Touch | Không cần nút lái riêng: joystick = bánh lái |

### 6.4 Cân đẩu vân (thay chiêu Bay — W5.4)

| | |
|---|---|
| Vào | Giữ/nhấn chiêu như hiện tại — **không thêm nút**. Chỉ đổi hình (mây ngũ sắc) và thêm chip |
| Chip | "Cân đẩu vân · 24 m" + nội lực còn lại dạng 3 chấm |
| Trần | Chạm trần hang → chip nhấp nháy 1 lần, không toast (AC-25.4) |
| Migration | Người chơi cũ có Bay: lần đầu vào game sau update hiện `Toast` 1 lần: "Cân đẩu vân đã về tay!" (AC-25.3) |

### 6.5 Cổng đá cổ (E — W5.5)

| | |
|---|---|
| Vào | `E` ở cổng → **bảng chọn đích**, không phải panel lớn: danh sách 5 dòng, mỗi dòng = tên cổng + chi phí nội lực + trạng thái |
| Trạng thái dòng | đã kích hoạt + đủ nội lực = bấm được; đã kích hoạt + thiếu = mờ + "cần 18 ☯"; chưa kích hoạt = ổ khoá + "cần đá khắc" |
| Không hợp lệ | Đang hội thoại/mini-game/trên phương tiện → `E` không mở gì, prompt nói lý do (AC-26.4) |
| Đến nơi | Fade 300 ms, không toast; chip hiện tên cổng 2 giây |
| Bản đồ | Cổng đã kích hoạt hiện icon riêng trên bản đồ giấy |

### 6.6 Trong hang (W4.5–4.6)

| | |
|---|---|
| Vào | Qua cửa thác. Chip: "Hang Bí Mật · Tầng 2" (cần `floor` export — hôm nay `SecretCave.gd:11-12` hardcode `floor1`) |
| Tối | Prompt khi chưa bật đèn: "Tối quá — F để bật đèn pin" (đã có sẵn câu này trong `SecretCave.gd:227`) |
| Bản đồ hang | **Không** vẽ map tự động ở R2. Dùng "trại nghỉ" làm mốc: chip hiện "cách trại 3 phòng" khi đã qua trại |
| Ngất | Vignette đỏ 20% + fade → tỉnh ở trại gần nhất, toast "Tỉnh dậy ở trại." (AC-20.5) |
| Bẫy sàn sập | Rơi: camera giữ, fade trắng 200 ms, toast "Rơi xuống hầm — không mất gì" (AC-20.2) |
| Bẫy khí ngủ | Overlay xanh-mờ 40% + nhịp đi chậm; **không** khoá input, không giật (AC-20.3) |
| Kẻ săn kho báu | Prompt "E · Trói" khi ở sau lưng; thành công → "Công an đang tới…" → 8–20 s sau toast thưởng (AC-21.2) |
| Touch | Nút `E` 88 px (dùng chung §5.3) + nút đèn pin **chỉ trong hang**, 88 px ở `(30, 452)` — trên joystick, không đè rail trái |

### 6.7 Mini-game (hòm — W4.2–4.4)

Kế thừa `PuzzlePanel` (720 px, gợi ý 660, status 660×26). Bổ sung:

| Thành phần | Vị trí | Nội dung |
|---|---|---|
| Tiêu đề | trên cùng, Baloo2 26 | tên cơ chế + chip bậc (màu rarity, **không** chữ màu) |
| `ChainPips` | cạnh tiêu đề | chỉ Hòm Huyền thoại: 3 chấm + đồng hồ đếm ngược |
| Gợi ý | dưới tiêu đề, 660 | 1–2 dòng, chữ 15 |
| Sân chơi | giữa | theo cơ chế, **luôn ≥ 640×360** để chạm được |
| Dòng trạng thái | dưới sân, 660×26 | "Còn 2 lượt · 0:38" hoặc "Sai — thử lại sau 60 s" |
| Thoát | góc trên-phải, 72 px | `Esc` / nút X → `ConfirmSheet` "Bỏ hòm? (vẫn khoá 60 s)" (E22) |

**9 cơ chế mới — nguyên thuỷ tương tác** (mỗi cơ chế chỉ được dùng 1–2 nguyên thuỷ, để chạm và chuột là một):

| Mini-game | Nguyên thuỷ | Ghi chú chạm |
|---|---|---|
| Ghép tranh trượt | tap ô kề ô trống | không kéo — tap chính xác hơn trên màn nhỏ |
| Mê cung bi | kéo nghiêng (drag vector) | 1 ngón, không cần gyro |
| Cân đĩa đá | kéo-thả quả cân | thả về rãnh gần nhất (snap 24 px) |
| Câu đố dân gian / ghép chữ | tap chữ cái theo thứ tự | bàn phím ảo tự vẽ, không dùng bàn phím hệ thống |
| Gương dẫn tia sáng | tap gương để xoay 45° | không kéo xoay (dễ trượt) |
| Tháp Hà Nội | tap cột nguồn → tap cột đích | 2 tap, không kéo |
| Ô ăn quan | tap ô để bốc | hiện trước số sỏi sẽ rải |
| Sokoban đẩy tượng | vuốt theo hướng | vuốt ngắn 1 ô, không quán tính |
| Hòm Huyền thoại | tổ hợp 3 cái trên | `ChainPips` + đồng hồ |

**Luật chung:** mọi mini-game phải chơi được **chỉ bằng tap** nếu có thể; nếu cần kéo thì ngưỡng snap ≥ 24 px và có phản hồi "đã bắt" ngay khi chạm.

### 6.8 Căn cứ (E ở cửa chòi — W3.5)

Panel giấy 1080×624, **3 tab dọc** + 2 hành động ở chân:

```
┌ SỔ CĂN CỨ ─────────────────────────────── cấp 3/5 ─┐
│ [Nâng cấp]  │  CĂN CỨ CẤP 3 — "Chòi có sàn"        │
│ [Xưởng chế] │  ┌───────────────────────────────┐   │
│ [Trưng bày] │  │ hình khối cấp hiện tại        │   │
│             │  └───────────────────────────────┘   │
│             │  Lên cấp 4 — 3.500 xu                │
│             │  ▸ 12/20 tre   ✓ đủ                  │
│             │  ▸  3/5 đá màu  ✗ thiếu 2            │
│             │  [ Nâng cấp ]  (mờ + lý do)          │
├────────────────────────────────────────────────────┤
│ [Ngủ một đêm]                    [Bản đồ kho báu]   │
└────────────────────────────────────────────────────┘
```

| Tab | Nội dung | Trạng thái bắt buộc |
|---|---|---|
| Nâng cấp | hình cấp hiện tại, giá cấp sau, 6 dòng vật liệu (đủ/thiếu), nút | đủ / thiếu / **cấp 5 = "Đã đủ đẹp"** (không disable trống) |
| Xưởng chế | lưới công thức 2 cột, mỗi dòng 3 chip nguyên liệu | chế được / thiếu / **khoá cấp 2** (banner "Cần căn cứ cấp 2") |
| Trưng bày | lưới chọn từ Album (chỉ mục **đã gặp**), ô đang trưng bày có viền son | trống (gợi ý) / đã chọn / đổi ngay |
| Ngủ | `ConfirmSheet`: "Ngủ đến sáng mai? Tiến trình sẽ được lưu." | luôn có |
| Bản đồ kho báu | mở **Bản đồ giấy** với 3 ghim đỏ, không ghim đã mở | cấp < 4: ẩn nút + "Cần cấp 4" |

**Không có trong tab Nâng cấp:** không thanh tiến trình phần trăm, không "sắp đạt được", không hiệu ứng mua. Trẻ con 10 tuổi phải hiểu trong 3 giây: *thiếu gì, bao nhiêu, bấm vào đâu*.

### 6.9 Lễ hội (ngày 29–35 — W6.1–6.4)

| | |
|---|---|
| Vào | Tự động khi `SeasonRules.info().festival = true` (`SeasonRules.gd:42`, mốc 29, độ dài 35) |
| Chip | "Hội làng · ngày 31/35" + 1 dòng điểm hôm nay |
| Bảng điểm | Mở từ **bảng tin làng** (không phải HUD): 4 hoạt động × điểm cao nhất hôm nay |
| Chợ đêm | Panel giấy, 6 món, giá bằng tem, món đã mua = dấu "ĐÃ CÓ" (không mờ) |
| Pháo hoa | Bật/tắt bằng nút trên chip; mặc định **bật**, tự tắt nếu FPS < 45 (dùng `AutoQuality`) |
| Hết hội | Ngày 35 → `ConfirmSheet` "Hội đã tan. Xem tổng kết mùa?" (không tự mở giữa cảnh thi — E32) |

### 6.10 Chụp ảnh (Should — US-10)

| | |
|---|---|
| Vào | Từ Album → tab Nhật ký → nút "Chụp ảnh"; hoặc `P` **chỉ khi** Album đang mở (không thêm phím toàn cục) |
| Trong chế độ | Ẩn toàn bộ HUD trừ khung ngắm 3×3 mờ + "Chụp" + "Thoát"; khoá di chuyển (AC-10.1) |
| Ảnh thứ 13 | `ConfirmSheet` "Album đầy (12 ảnh). Xoá ảnh cũ nhất?" — **không** tự xoá (E15) |
| Không mở được | Đang hội thoại/mini-game → nút mờ + "Không chụp được lúc này" (AC-10.4) |

---

## 7. Màn hình theo phase

### 7.1 Phase A — không có màn hình mới

A là đóng gói. Ảnh hưởng UI duy nhất:

| Việc | Ảnh hưởng UI | Cần làm |
|---|---|---|
| Nén texture / LOD | không đổi bố cục | kiểm ảnh A/B ở 3 cảnh (đêm, nước, hang) — nếu mờ thì hoàn nguyên (E3) |
| `fetch_assets` | chỉ dev | không có màn hình người chơi |
| Tách `SceneRebuilder` | không | nhưng phải giữ `_ui_menu_active()` đúng — thêm `album_open()`, `base_open()` khi có |

### 7.2 Phase B — Album & Nhật ký

**Đặc tả đầy đủ: `docs/UI-ALBUM.md`** (910 dòng: 6 tab dọc, lưới 4 cột 190×182, token giấy, nhật ký kẻ dòng, tổng kết mùa, bàn phím, responsive, accessibility). Ở đây chỉ chốt 6 bất biến mà mọi thay đổi sau phải giữ:

1. **Lưới giữ thứ tự in sẵn**, không sắp lại theo "đã gặp" — gặp mục mới thì ảnh hiện tại chỗ, lưới không nhảy.
2. **Mục chưa gặp = khung ảnh trống** + `?` + gợi ý vùng, **tuyệt đối không có tên** (AC-06.3).
3. **Cửa vào: 2 cửa** — nút Book trên rail trái (`GameHUD.gd:154`) + Sổ tay → Bộ sưu tập → nút "Mở Album" (`7c8f239`); quyết định cũ "một cửa qua Sổ tay, không nút HUD mới" bị code vượt — xem §2.
4. **Nhật ký 1 dòng/ngày, mới nhất trên cùng**, 1–2 ngày trống = dòng kẻ mờ, ≥ 3 ngày = "dấu lặng" (AC-08.1/08.2).
5. **Toast "Đã ghi vào bộ sưu tập: …" chỉ 1 lần/mục** (AC-07.4) — và chỉ khi mục **mới**, không phải lần 2.
6. **Mở Album khi đang hội thoại/mini-game = không mở, không pause chồng** (AC-06.6, E12).

**Trạng thái triển khai (W1.11–15 + `bf7f431`/`7c8f239`, `main` @ `7c8f239`):** `AlbumPanel` 6 tab dọc — **5 nhóm sưu tầm (Cá, Hoa & cây, Côn trùng, Vật phẩm hang, Tem) + Nhật ký**, khung giấy 1120×648 (`FRAME_SIZE`), ô 190×182 (`CARD_SIZE`), tem 240×150 (`STAMP_SIZE`); mở từ **nút Book HUD** hoặc **nút "Mở Album" trong Sổ tay**. Trạng thái ô: **khoá** (khung trống + `?` + gợi ý vùng, **không tên, không lộ id**), **đã mở** (tên + nơi gặp + ngày mùa), **mới trong ngày** (đánh dấu đúng 1 lần); thiếu bảng album → trang lỗi giấy; tab Nhật ký trống → trang trống. Mở panel → gọi `album_tem_sync` (tem dẫn xuất mỗi `new_day`); `_ui_menu_active()` coi Album đang mở là UI menu (`bf7f431`); gate AC-06.6 im lặng (hội thoại/cutscene/puzzle/shop/bản đồ/đang ngắm → không mở, không toast). Phím: `←/→` chuyển tab, `Esc`/`J` đóng; dữ liệu đọc qua `get_at` (một cửa chỉ áp cho ghi). Kiểm: `test_album_panel.gd` (14 test) + `test_album_guards.gd` + `test_album_hooks.gd` + `test_journal.gd`.

**Hai điểm từng phải sửa so với PRD (đã báo @ProductSpec; B-1 đã đồng bộ ở PRD v2.2):**

| # | Vấn đề | Đề xuất |
|---|---|---|
| B-1 | AC-06.2 (v2.2+) nói Album có **đúng 6 tab** — 5 nhóm sưu tầm + **Nhật ký**; AC-10.2 nói ảnh vào **khối đầu tab Nhật ký** | Đã khớp: **5 tab sưu tập + 1 tab Nhật ký**; ảnh là **khối đầu tiên trong Nhật ký** (tối đa 12 thumbnail); "Tổng kết mùa" là **nút ở chân rail**, không phải tab |
| B-2 | PRD/`TECH-PLAN` ghi `UI-ALBUM.md` 723 dòng; **thực tế 910 dòng** | Sửa số trong PRD §12.1 |

### 7.3 Phase C — Căn cứ: xem §6.8

Bổ sung ngoài panel: **hình khối ngoài trời** phải đổi rõ ở cả 5 cấp — đây là phần "thấy mình lớn dần" (AC-11.2). Tiêu chí nhìn: từ cổng làng, **phải phân biệt được cấp 1 với cấp 3** mà không cần vào panel; cấp 5 phải có ít nhất 2 chi tiết mới ở **silhouette** (không chỉ thêm đồ trang trí nhỏ).

### 7.4 Phase D — Hang & mini-game: xem §6.6, §6.7

Bổ sung: **màn hình "tường giả"** — khi soi đèn/bắn công tắc trúng, viên đá **rung 200 ms rồi lún xuống** (không nổ, không bụi mù) + prompt "Có lối đi". Người chơi phải hiểu ngay đó là lối, không phải hiệu ứng.

### 7.5 Phase E — Phương tiện: xem §6.1–6.5

Bổ sung: **chuỗi mở khoá** dùng lại `QuestHud` + Sổ, không có màn hình riêng. Mỗi phương tiện có đúng 1 thẻ nhiệm vụ trong Sổ, tiến độ "2/3 lông khỉ vàng" nằm trong dòng phụ.

### 7.6 Phase F — Lễ hội & tổng kết: xem §6.9

**Trang tổng kết mùa** (mở rộng trang B đã có): 5 con số + 1 danh hiệu + 1 nút. Không biểu đồ, không so sánh với người khác, không "bạn đã thua". Người chơi chưa gặp gì → hiện 0, không chia 0 (AC-29.4).

---

## 8. Bảng trạng thái toàn cục

Mỗi màn hình phải có đủ 6 trạng thái. Ô trống = **không được phép** không có.

| Màn hình | Loading | Empty | Error | Success | Disabled | Locked |
|---|---|---|---|---|---|---|
| Album (6 tab) | lưới mờ 120 ms khi mở | "Chưa gặp con nào ở đây — ra ven suối thử nhé" + 1 gợi ý | data lỗi → banner "Không đọc được bộ sưu tập" + Thử lại | mục mới có chấm son 6 px + toast 1 lần | — | ô chưa gặp |
| Nhật ký | 3 dòng xương 80 ms | "Hôm nay chưa có gì — đi ra ngoài đi" | như trên | dòng mới ở đầu, không nhảy scroll | — | — |
| Tổng kết mùa | số đếm từ 0 → N 400 ms | 0 mọi thứ, không chia 0 | "Chưa chốt được mùa" + Đóng | danh hiệu hiện bằng con dấu son | — | — |
| Căn cứ | hình khối mờ 200 ms | "Căn cứ cấp 1 — một tấm ván và ước mơ" | "Không đọc được căn cứ" + Thử lại | cấp mới: hình đổi + toast | thiếu vật liệu (nút mờ + lý do) | cấp 5 = "Đã đủ đẹp" |
| Xưởng chế | lưới xương | "Chưa có công thức nào — mở khoá bằng cách nâng cấp" | món lỗi bị **bỏ qua**, không crash (AC-12.5) | toast "Chế được: …" | thiếu nguyên liệu | cấp < 2: banner |
| Trưng bày | — | ô trống + "Chọn một món từ Album" | id lạ → giữ mục cũ (AC-13.3) | đổi ngay, không reload | — | cấp < 3 |
| Mini-game | sân chơi mờ 100 ms | — | đề lỗi → "Hòm này kẹt rồi" + Đóng, không trừ đồ | thắng: hòm mở + toast phần thưởng | sai → khoá 60 s + đổi đề (E22) | bậc thiếu → lỗi rõ, **không hạ bậc** (E21) |
| Phương tiện | chip "Đang chuẩn bị…" 200 ms | — | kẹt hình học → "Về điểm an toàn" (E23/E28) | vào/ra mode sạch | hết gió / hết nội lực | chưa mở khoá |
| Cổng dịch chuyển | fade 300 ms | — | không tới được → "Cổng đang bận" | tới nơi, chip tên cổng 2 s | thiếu nội lực | chưa có đá khắc |
| Chợ tem | — | "Chợ chưa mở — chờ hội làng" | — | mua xong: tem trừ, món "ĐÃ CÓ" | thiếu tem | hết mùa: quầy đóng |
| Ảnh | thumbnail mờ | "Chưa có ảnh nào — chụp một tấm đi" | ảnh hỏng → bỏ qua (AC-10.4) | ảnh mới ở đầu | — | đầy 12 → hỏi xoá |

---

## 9. Accessibility

### 9.1 Tương phản (đo bằng công thức WCAG, hex thật)

| Cặp | Tỉ lệ | Đạt |
|---|---|---|
| `INK #f5f7f2` trên `PANEL_BG` (cảnh tối) | ≥ 12:1 | ✔ AAA |
| `MUTED` (62% trắng) trên kính tối | ~7:1 | ✔ AA |
| `ACCENT #edcc8c` trên kính tối | ≥ 9:1 | ✔ AAA |
| mực `#2b2016` trên giấy `#b79860` | ~6.3:1 | ✔ AA |
| mực nhạt `#422e1d` trên giấy | ~5.0:1 | ✔ AA |
| `GOLD` trên giấy | ~1.3:1 | ✘ **cấm dùng** |
| `WAX #7d2620` (chỉ đồ hoạ) trên giấy | ~3.5:1 | ✔ (đồ hoạ ≥ 3:1) |

### 9.2 Bàn phím & focus

- Mọi panel: `Tab` đi tới, `Shift+Tab` lùi, `Enter`/`Space` kích hoạt, `Esc` đóng.
- **Focus phải nhìn thấy được:** vòng 2 px `WAX` trên giấy, 2 px `ACCENT` trên kính. Hiện `JournalPanel` đặt `focus_mode = FOCUS_NONE` cho nút tab — phải sửa khi làm Album (đây là lỗi a11y thật, không phải sở thích).
- Không bẫy focus trong panel: `Tab` ở phần tử cuối quay về đầu panel, không nhảy ra HUD phía sau.
- Phím tắt trong panel chỉ dùng `Esc`, `Tab`, mũi tên, `Enter`. Không thêm phím chữ.

### 9.3 Đọc & hiểu

- Câu tối đa **2 dòng**; mỗi dòng ≤ 60 ký tự trên giấy, ≤ 34 trên touch.
- Không viết hoa toàn bộ quá 4 từ (tiêu đề khung là ngoại lệ).
- Số luôn kèm đơn vị: "3.500 xu", "18 m", "còn 60 s".
- Không dùng từ mơ hồ: "một chút", "vài cái". Luôn là số.

### 9.4 Chuyển động & ánh sáng

- Không nhấp nháy > 3 lần/giây ở bất kỳ đâu (động kinh cảm quang).
- Flash toàn màn hình: alpha ≤ 0.35, ≤ 120 ms, tối đa 1 lần/2 s.
- Mọi animation UI ≤ 250 ms, easing ra nhanh (`ease_out`). Không animation nào chặn input.
- **Giảm chuyển động:** R1 **không** thêm setting mới (ngoài phạm vi PRD). Thay vào đó: mọi chuyển động đều ≤ 250 ms và không có parallax/zoom lớn, nên không cần tắt. Nếu @ProductSpec duyệt, thêm 1 toggle vào trang Cài đặt ở R3 (§12 Q-UI-4).

---

## 10. Motion & âm thanh

| Việc | Thời lượng | Easing | Âm |
|---|---|---|---|
| Panel mở | 140 ms, scale 0.98→1 + alpha | ease_out | `ui_open` (đã có) |
| Panel đóng | 100 ms, alpha → 0 | ease_in | `ui_click` |
| Tab đổi | 90 ms, cross-fade nội dung | linear | `ui_click` |
| Toast vào/ra | 120 / 180 ms | ease_out | không |
| Chip mode bật/tắt | 120 ms | ease_out | không |
| Mục album mới | 400 ms "hiện ảnh" (alpha 0→1 + 2 px dịch lên) | ease_out | `chime` nhẹ, 1 lần |
| Nâng cấp căn cứ | 600 ms hình khối mới mọc lên | ease_out | `build` |
| Sai mini-game | 180 ms rung ngang 4 px | ease_in_out | `wrong` |
| Ngất | 500 ms fade đen | linear | nhạc trầm xuống |

**Nguyên tắc:** âm thanh **không bao giờ** là tín hiệu duy nhất (phải có hình). Người chơi tắt tiếng vẫn chơi được.

---

## 11. Responsive & cách kiểm

### 11.1 Ma trận thiết bị phải chạy

| # | Thiết bị | Độ phân giải | Điều cần kiểm |
|---|---|---|---|
| D1 | Desktop 16:9 | 1920×1080 | mốc chuẩn, mọi thứ đúng |
| D2 | Laptop | 1366×768 | chữ 14 px còn đọc được, không tràn |
| D3 | Desktop 21:9 | 2560×1080 | letterbox hai bên, HUD vẫn dính góc (HudArt anchor) |
| T1 | Tablet | 1280×800 | scale 1.11, chạm 47 dp ✔ |
| T2 | Điện thoại 20:9 | 1080×2400 | **ca khó nhất**: scale 0.5, viền đen 80 dp mỗi bên |
| T3 | Điện thoại 16:9 | 1080×1920 | scale 0.5, không viền |

### 11.2 Cách bật chế độ chạm trên desktop

`AutoQuality.is_touch_needed()` trả `true` khi có cờ `--touch-controls` (hoặc `--no-touch-controls` để tắt). Nghĩa là **kiểm mobile không cần điện thoại**:

```
godot --path D:\game -- --touch-controls
```

Đây là cách duy nhất để so sánh "có/không hotbar" ở §5.3 — chạy 2 lần, chụp 2 ảnh.

### 11.3 Cách chụp ảnh để nghiệm thu

Repo đã có bộ capture: `tools/CapturePuzzles.gd`, `tools/CaptureSecretCave.gd`, `tools/ui/extract_hud_art.py` (sinh `layout.json`). Mọi màn hình mới **phải** có script capture cùng dạng, ghi vào `artifacts/golden/` (đúng cổng QC "chạy game thật" của PRD).

### 11.4 Checklist 8 điểm cho mỗi ảnh chụp

1. Không có chữ nào < 11 dp trên thiết bị đích.
2. Không nút nào < 44 dp trên touch (đo bằng overlay 88 px).
3. Không phần tử nào nằm trong vùng gesture/notch.
4. Không chữ nào bị cắt giữa từ (kiểm tiếng Việt có dấu — dấu thanh là chỗ hay bị cắt).
5. Mọi trạng thái "không bấm được" có lý do hiện trên màn hình.
6. Ảnh đêm: HUD vẫn đọc được (kiểm ở 22:00 trong game).
7. Ảnh mưa/bão: prompt không bị mưa che (HUD luôn trên VFX).
8. `--touch-controls`: không có nút nào chồng nhau (joystick / E / Nhảy / vòng chiêu / thanh đáy).

---

## 12. Khoảng trống & 5 câu hỏi

### 12.1 Khoảng trống tôi phát hiện (cần quyết, không tự sửa)

| # | Vấn đề | Bằng chứng | Đề xuất mặc định |
|---|---|---|---|
| UI-1 | Nút cảm ứng nhỏ hơn ngưỡng ~2 lần trên điện thoại | `MapPanel.gd:36` (42 px), `CombatHUD.gd:26` (58 px) ÷ scale 0.5 = 21–29 dp | `TOUCH_SCALE = 2.0` cho vùng điều khiển khi touch; **không** đổi `project.godot` |
| UI-2 | Không nhảy được trên điện thoại | `GameHUD.gd:408` `action_cluster.visible = false` | Bật cụm này **chỉ trên touch**, giữ 1 nút Nhảy 88 px |
| UI-3 | Không có nút `E` (tương tác) trên chạm | không có binding nào ngoài phím | Nút `E` 88 px, chỉ hiện khi `PromptLine` có nội dung |
| UI-4 | Hotbar 15 ô hiện trên touch, trùng vòng chiêu | `GameHUD.gd:893` `visible = is_touch_needed()`; `CombatHUD.gd` `hotbar` tên `RadialSkills` | **Đủ 15 đĩa quanh orb** như `7fb15be` (hoàn tác A 15/11/2026); bàn phím ẩn cả vòng |
| UI-5 | `J` mở Sổ, nhưng thành chiêu sau khi học Nhảy Sao | `GameHUD.gd:855-858` | Không thêm phím; Sổ đi bằng nút thanh đáy; `Shift+J` là tắt phụ |
| UI-6 | AC-06.2 (6 tab: 5 nhóm + Nhật ký) từng mâu thuẫn AC-10.2 (tab Ảnh) — đã đồng bộ ở PRD v2.2 | PRD §1.9 U1 | 6 tab: 5 nhóm sưu tầm + Nhật ký; ảnh là khối trong Nhật ký; Tổng kết mùa là nút chân rail |
| UI-7 | Panel đặt `focus_mode = FOCUS_NONE` → không dùng được bằng bàn phím | `JournalPanel.gd:207` | Bật focus cho mọi nút trong panel |
| UI-8 | `SecretCave.gd:11-12` hardcode `floor1` → chưa có nhãn tầng | đọc file | Chip tầng chỉ bật khi có `floor` export (việc của @Architect ở D) |

### 12.2 Năm câu cần chốt (mỗi câu có mặc định — "OK" là nhận cả năm)

**Q-UI-1 — Sửa kích thước chạm có nằm trong phạm vi R1 không?**
Mặc định: **có**, nhưng chỉ 4 file (`GameHUD`, `CombatHUD`, `MapPanel`, `HudRadialLayout`) và **không** đổi `project.godot`. Lý do: PRD hứa "APK ≤ 1,0 GB, mobile là cổng QC" — mà mobile hiện không bấm nổi. Nếu để R3 thì R1–R2 không kiểm được trên máy thật.

**Q-UI-2 — Có thêm nút Nhảy + nút E trên chạm không?**
Mặc định: **có**, cả hai 88 px, chỉ hiện ở touch. Không có 2 nút này thì 4/13 mini-game, hang, và mọi tương tác **không chơi được trên điện thoại**.

**Q-UI-3 — Hotbar 15 ô: bỏ trên touch hay giữ?**
**Đã chốt lại 15/11/2026 theo yêu cầu Thuong: GIỮ ĐỦ 15 ĐĨA quanh orb (bản `7fb15be`).** `hotbar` chính là vòng chiêu (không có hàng 15 ô riêng), nên ẩn cả vòng là mất 15 chiêu trên mobile. Người chơi chốt: trong combat cần mọi chiêu ngay một chạm, cụm 490×490 = 26% canvas là đánh đổi đáng giá; nút "…" + trang 9 chiêu của phương án A (`b873abc`) đã hoàn tác.

**Q-UI-4 — Có thêm setting "Giảm chuyển động" không?**
Mặc định: **không ở R1** (mọi animation đã ≤ 250 ms, không parallax). Thêm ở R3 nếu có người chơi phản hồi.

**Q-UI-5 — Ảnh chụp để ở đâu?**
Mặc định: **khối đầu tiên trong tab Nhật ký** (tối đa 12), giữ Album đúng 6 tab (5 nhóm + Nhật ký) như AC-06.2.

---

## 13. Bàn giao @SWE-Builder

### 13.1 Đường dẫn (đề xuất, theo pattern hiện có)

| Việc | File | Ghi chú |
|---|---|---|
| Album | `game/ui/album/AlbumPanel.gd` | + `AlbumTab.gd`, `AlbumCard.gd` nếu > 600 dòng |
| Căn cứ | `game/ui/base/BasePanel.gd` | 3 tab + chân |
| HUD chế độ | `game/ui/ModeChip.gd`, `game/ui/PromptButton.gd` | dùng chung cho 9 mode |
| Hang | `game/ui/CaveHud.gd` | chip tầng, đèn pin, khoảng cách trại |
| Phương tiện | `game/ui/VehicleHud.gd` | chip + ring + nút "Về bờ"/"Xuống" |
| Dùng chung | `game/ui/UiKit.gd` (mở rộng) | `CostRow`, `RecipeRow`, `EmptyState`, `ConfirmSheet` |

**Không** đặt script trong `D:\game\ui\` — đó là thư mục **asset** (`ui/fonts`, `ui/icons`, `ui/menu`). Script UI ở `game/ui/`.

### 13.2 Nối dây bắt buộc (3 chỗ, không hơn)

| Chỗ | Thay đổi |
|---|---|
| `GameHUD` | **Đã làm (W1.12)**: `album`, `open_album()`, `album_open()` + `album_button` rail trái (`:154`); `_unhandled_input` xử `album_open()` trước `journal_open()`; `base_open()` **chưa có** (chờ Phase C) |
| `SceneRebuilder._ui_menu_active()` | **Đã làm**: `hud.album_open()` có từ W1.12 (`:3983`); `bf7f431` cho `_ui_menu_active()` coi Album đang mở là UI menu + test khóa; `base_open()` chưa có — thiếu là pause sai |
| `JournalPanel` tab Bộ sưu tập | **Đã làm (`7c8f239`)**: dòng "Sắp có: …" thay bằng nút **Mở Album** (đóng Sổ tay rồi mở Album, không chồng 2 panel) + test |

### 13.3 Nghiệm thu từng màn hình (chạy game thật, không chỉ test)

| Màn hình | Cách kiểm | Đạt khi |
|---|---|---|
| Album | Mở từ **nút Book rail trái** hoặc **Sổ tay → Bộ sưu tập → Mở Album**, gặp 1 con cá mới | toast 1 lần, ô hiện ảnh tại chỗ, lưới **không nhảy**, `Esc`/`J` đóng về game |
| Album (chưa gặp) | Soi 1 ô trống | không có tên, có gợi ý vùng, không đọc được id |
| Nhật ký | Ngủ 2 đêm, 1 đêm không làm gì | đúng 2 dòng, đúng thứ tự, dấu lặng đúng |
| Căn cứ | Nâng cấp 1→2 với thiếu 1 vật liệu | nút mờ + lý do, **không trừ xu** (atomic) |
| Xưởng | Chế 1 món | trừ đúng, thêm đúng, toast đúng |
| Trưng bày | Chọn mục chưa gặp (giả lập id lạ) | giữ mục cũ, không crash |
| Hang tầng 2 | Đi từ tầng 1, ngất, hồi sinh | chip tầng đúng, tỉnh ở trại, không mất đồ |
| Mini-game | Chơi 1 loại mới **bằng chạm** | tap-only chơi được, sai → khoá 60 s + đề khác |
| Diều | Thả khi hết gió | prompt "chờ gió", không cất cánh |
| Thuyền | Lật giữa sông | về bờ, không mất đồ, nút "Về bờ" luôn bấm được |
| Cổng | Dịch chuyển khi thiếu nội lực | đứng yên tại cổng, lý do hiện rõ |
| Lễ hội | Ngày 29 | chip "Hội làng · 29/35", bảng điểm, chợ tem |
| Tổng kết | Save mới, chưa gặp gì | hiện 0, không chia 0, mở được |

### 13.4 Thứ tự làm (không làm song song để tránh vỡ HUD)

1. `UiKit` mở rộng (C1, C4, C5, C13, C15) — không đổi hành vi cũ.
2. Album (B) — **đã làm (W1.11–15 + `bf7f431`/`7c8f239`, `main` @ `7c8f239`)**: `AlbumPanel` 6 tab + nút Book HUD + nút "Mở Album" trong Sổ tay + hook một cửa + Nhật ký + Save v5; còn nghiệm thu `[G]` chạy game thật (bảng §13.3) và ảnh render đối chiếu thiết kế.
3. `ModeChip` + `PromptButton` + fix touch (§12 Q-UI-1/2/3) — **1 PR riêng**, có ảnh trước/sau.
4. Căn cứ (C).
5. Hang HUD + mini-game shell (D).
6. Phương tiện (E).
7. Lễ hội + tổng kết (F).

### 13.5 Điều tôi sẽ trả PR ngay

- Handler ghi thẳng `core.data["profile"][...]` thay vì qua service.
- UI tự đổi state (trừ xu, thêm vật phẩm) thay vì đọc `events`.
- Panel mới không khai báo với `_ui_menu_active()`.
- Nút < 88 px trên touch mode.
- Trạng thái "không bấm được" mà không có lý do trên màn hình.
- Thêm phím chữ mới, hoặc đổi ánh xạ `J`.

---

## 14. Chưa kiểm chứng (nói thẳng)

- **Album đã có code panel (W1.12) nhưng chưa chụp ảnh render trong Godot để đối chiếu thiết kế**; các màn hình khác (Căn cứ, lễ hội…) vẫn chưa dựng scene. Lần render thật đầu tiên cần xem ảnh trước khi nói "giao diện đã đúng".
- **Số dp là tính, không phải đo.** Công thức `scale = min(w/1280, h/720)` đúng với `stretch canvas_items` + aspect mặc định, nhưng chưa chạy trên máy thật để xác nhận Godot làm tròn thế nào. Bước kiểm: cài APK lên 1 máy 20:9, chụp ảnh, đo bằng overlay 88 px.
- **Tương phản tính bằng công thức trên hex**, chưa đo bằng máy đo màu trên màn hình thật (màn hình ngoài trời giảm tương phản nhiều hơn hex nói).
- **"Không có nút E trên chạm"** kết luận từ việc đọc `GameHUD`/`TouchJoystick`/`AutoQuality` — chưa chạy `--touch-controls` để xác nhận bằng mắt. Nếu có nút E ở nơi khác mà tôi chưa thấy, §5.3 sẽ sai ở dòng đó.
- **Hotbar trên touch** (`GameHUD.gd:893`) — **hoàn tác 15/11/2026 theo yêu cầu Thuong**: vòng chiêu là nơi duy nhất để bấm chiêu; code hiện đủ 15 đĩa quanh orb như `7fb15be` (nút "…" + trang 9 chiêu đã xoá); xem §5.3.
- **`SecretCave` chưa có `floor` export** — chip "Tầng 2/3" ở §6.6 là thiết kế cho trạng thái sau khi @Architect làm W4.5, không phải hiện trạng.
- **Chưa đối chiếu lần cuối với PRD về C/D/E/F:** PRD hiện ở v2.10 (đồng bộ trạng thái + chốt 2 điểm lệch spec 15/11), nếu @ProductSpec sửa AC thì bảng §13.3 phải cập nhật theo. Riêng phần B đã khớp: PRD AC-06.4/07.3 và bảng §13.2/§13.3 ở tài liệu này đã đồng bộ cùng ngày.

---

## 15. Changelog

- **v1.4 — 15/11/2026 (@UI-Designer):** thêm tài liệu thiết kế **`UI-HUD-CORNER.md`** (R1 của Sếp: cụm vòng chiêu góc dưới-phải quá to, che màn hình). Thiết kế mới: quạt tổ ong bám góc — orb 80 px tại (1190, 630), 14 đĩa mặt 64 px trên lattice 90×78, vùng chạm ẩn 88 px = 44 dp (giữ ngưỡng AC), bbox 490→**387×306 px (−50,7%)**, cặp Nhảy/E chuyển sang cột (740..828) cạnh trái cụm giữ rule mép 96 px, feed thu `offset_right 140→88`. Con số trong §3.3 vẫn là code hiện tại cho tới khi SWE implement; §5.1/§5.2 đã ghi chú chuyển tiếp. Docs-only, không đụng code.
- **v1.3 — 15/11/2026 (@UI-Designer):** đồng bộ §3.3 và §5.2 với HUD sau `330ce43` (AC-03B.4): `GAP` cụm dưới 10 → **96 px = 48 dp** cả hai mép, thêm dòng `ACTION_STEP` 104 và `CombatHUD.EDGE` 50 (nhấc cung 38 px theo đường chéo); câu cảnh báo "27 px trong vùng gesture" ở §5.2 đổi thành **đã nhấc**, kèm số đo thật từ `tools/MeasureHudDiscs.gd`: Nhảy mép phải **96 px** / mép đáy **200 px**, E **96/96 px**, đĩa gần nhất cách cặp nút **6,4 px**, không chồng. Không đổi AC, không đụng code/test.
- **v1.2 — 15/11/2026 (`e678c13`):** đồng bộ theo HEAD `baff801` — Album/Sổ đã có code (W1.11–15), hoàn tác phương án A về 15 đĩa quanh orb, chốt 2 điểm lệch spec với PRD v2.10 (AC-06.4, AC-07.3).
- **v1.1 — 14/11/2026:** đồng bộ W1.8 — nút Nhảy/E 88 px, joystick `TOUCH_EDGE` 96 px, bảng khoảng cách chạm, phương án A tạm chốt (sau đó hoàn tác ở v1.2).
- **v1.0 — 14/11/2026:** bản đầu — kiến trúc thông tin, design system, chế độ HUD theo hoạt động, màn hình từng phase, trạng thái, accessibility, bàn giao.
