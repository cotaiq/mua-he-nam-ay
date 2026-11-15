# UI-ALBUM — Album sưu tập & Nhật ký

| | |
|---|---|
| **Dự án** | Mùa Hè Năm Ấy — Godot 4.7.2 + GDScript, `D:\game` |
| **Tính năng** | W2 — Album sưu tập (5 nhóm) + Nhật ký + Tổng kết mùa |
| **Tài liệu** | Thiết kế UI/UX (luồng, wireframe, trạng thái, thành phần, điều hướng) |
| **Phiên bản** | v1.1 — 2026-11-15 (đối chiếu code W1.11–W1.15 theo `main` `98eaf9f`) |
| **Tác giả** | @UI-Designer |
| **Nguồn** | `docs/PRD.md` v1.1 (§4.2, US-05→US-08), `docs/TECH-DESIGN.md` §4 (đặc biệt §4.8 contract), `GameHUD.gd`, `game/quest/JournalPanel.gd`, `game/ui/MapPanel.gd`, `game/ui/Glass.gd`, `game/ui/HudArt.gd`, `game/menu/RpgMenuTheme.gd`, `game/menu/RpgMenuFrame.gd`, `game/life/UiKit.gd`, `assets/data/rarity.json`, `assets/data/seasons.json` |
| **Trạng thái** | Thiết kế gốc, **đã triển khai trong code** (W1.11–W1.15: `game/ui/AlbumPanel.gd` + hook + nhật ký + Save v5) — **chưa chụp ảnh render để đối chiếu thiết kế** (xem §16) |

> Đây là tài liệu thiết kế. Nó **không** sửa code, không tạo scene, không đổi schema. Mọi con số kích thước là **logical px trên canvas 1280×720** của project.

---

## 0. Sáu quyết định chính

1. **Album là một trang giấy trong Sổ tay, không phải dashboard.** Dùng đúng `RpgMenuFrame` (giấy + viền son kép) và `RpgMenuTheme` của các màn pause hiện có, nên Album trông như cùng một cuốn sổ với Sổ tay / Túi đồ / Bản đồ.
2. **Hai cửa vào, không thêm hotkey toàn cục (theo code, W1.12 + `7c8f239`).** Album mở bằng **nút Book** trên rail trái (`GameHUD.gd:154`, icon `book-open`, 46×46, dưới nút Bản đồ) hoặc **nút "Mở Album"** cuối tab Bộ sưu tập của Sổ tay (`JournalPanel.gd:427` — đóng Sổ tay trước rồi mở Album, không chồng 2 panel). `J` **chỉ mở Sổ tay** và **đóng** Album khi Album đang mở — không có phím mở Album. Thiết kế gốc trong tài liệu này ("`J` → tab Bộ sưu tập → `Enter`") không theo code. Mọi phím chữ không modifier đều đã bị game dùng (`Q R H G B Z Y J L U P M T…`), nên vẫn giữ nguyên tắc không thêm hotkey.
3. **Sáu tab dọc bên trái** — 5 nhóm + **Nhật ký** — cộng nút **Tổng kết mùa** ở chân rail. Tổng kết mùa không phải tab vì nó chỉ có nghĩa một lần mỗi mùa.
4. **Lưới giữ thứ tự in sẵn, không sắp lại theo "đã gặp".** Mỗi mục có chỗ cố định như một trang album thật; gặp mục mới thì ảnh *hiện ra tại chỗ*, lưới không nhảy. Xem §5.1 để có lý do và hệ quả.
5. **Mục chưa gặp = khung ảnh trống**, không phải ô xám vô hồn: nền giấy sẫm + gạch chéo mờ + `?` lớn + **gợi ý vùng** ("ven suối"), tuyệt đối không có tên (đúng contract: `name` rỗng).
6. **Nhật ký là trang giấy kẻ dòng**, mỗi ngày một dòng, **mới nhất trên cùng**; ngày không chơi không bị xoá khỏi mạch — 1–2 ngày trống vẽ dòng kẻ mờ, từ 3 ngày trở lên gộp thành một "dấu lặng".

---

## 1. Ràng buộc đọc từ repo

### 1.1 Canvas và cái "responsive" thật của game này

| Hạng mục | Giá trị thật | Nguồn |
|---|---|---|
| Canvas logic | **1280 × 720** | `project.godot:22-23` |
| Cửa sổ mặc định | 1920 × 1080 | `project.godot:24-25` |
| Stretch | `canvas_items` | `project.godot:26` |
| Stretch aspect | **không set** → mặc định `keep` (có viền đen hai bên) | `project.godot` |
| Hướng Android | landscape (4) | `project.godot:27` |
| Cỡ chữ HUD | 14–16 px, nhãn phụ 11–13 px | `GameHUD.gd:469`, `MapPanel.gd:150` |
| Nút cảm ứng | 42 px (rail bản đồ), 44 px (nút icon HUD) | `MapPanel.gd:36`, `GameHUD.gd:520` |

Hệ quả: **UI không bao giờ phải reflow theo chiều rộng thiết bị** — nó luôn vẽ trên 1280×720 rồi được scale. "Responsive" ở đây nghĩa là: (a) vừa khít 1280×720, (b) chừa lề an toàn cho máy có thanh gesture, (c) có một chế độ `compact` nếu sau này ai đổi `stretch/aspect` sang `expand`. Chi tiết §11.

### 1.2 Theme đang có — không tạo theme mới

`RpgMenuTheme.make()` đã là theme của mọi màn pause. Album **thừa hưởng nguyên**, chỉ thêm 3 thứ: màu giấy ảnh, màu mực trên giấy, và font tiêu đề `Baloo2`.

| Token | Giá trị | Dùng ở đâu |
|---|---|---|
| `CREAM` | `#f4e6c7` | chữ chính trên nền tối, tiêu đề |
| `GOLD` | `#d7ae5f` | viền, nhấn — **chỉ trên nền tối** |
| `MUTED` | `#b6aa94` | chữ phụ — **chỉ trên nền tối** |
| `WOOD` | `#39271d` | nền nút |
| `BAND` | `#49311a` | dải đầu/cuối của `RpgMenuFrame` |
| `PAPER` | `#b79860` | mặt giấy (đã vẽ sẵn trong frame) |
| `GILT` | `#caa254` | viền kép |

### 1.3 Pattern panel đang có

`JournalPanel`, `MapPanel`, `ShopPanel` đều: `extends Control` → `set_anchors_and_offsets_preset(PRESET_FULL_RECT)` → `process_mode = ALWAYS` → `get_tree().paused = true` → `signal closed` → `queue_free()`. **Không panel nào là `.tscn`.** Chúng dựng Control bằng code, dùng `MenuFrame` + `MenuTheme`.

→ Album theo đúng pattern này. §9 có tên node đề xuất, nhưng khuyến nghị **không** tạo `.tscn` (xem §9.1).

### 1.4 Một điểm phải sửa trong brief: `ui/` không phải thư mục script

Brief gợi ý `ui/album/AlbumScreen.tscn`. Nhưng `D:\game\ui\` là **thư mục asset**: `ui/fonts/Baloo2.ttf`, `ui/icons/*.svg`, `ui/menu/*.svg`. Script UI nằm ở `game/ui/` (`Glass.gd`, `HudArt.gd`, `MapPanel.gd`).

Đề xuất: `game/ui/album/` cho script. Nếu buộc phải có `.tscn`, đặt `game/ui/album/AlbumScreen.tscn` — **không** đặt dưới `ui/`, và không thêm `.gd` vào `ui/` vì sẽ lẫn với asset pack.

### 1.5 Ba chỗ code phải nối dây — ✅ đã xong (W1.12 + `bf7f431` / `7c8f239`)

Bảng dưới giữ lại thiết kế ban đầu để đối chiếu; cột phải là những gì code thật đã làm (kiểm trên `main` `98eaf9f`):

| Chỗ | Thiết kế trong tài liệu này | Thực tế đã làm |
|---|---|---|
| `SceneRebuilder._ui_menu_active()` | thêm `hud.album_open()` — nếu thiếu, mở Album vẫn bị coi là "đang chơi" (AC-05.6) | ✅ **Đã xong (`bf7f431`)**: `_ui_menu_active()` (`SceneRebuilder.gd:3983`) kiểm `hud.album_open()` — Album đang mở được coi là UI menu, có test khoá (`test_album_panel.gd`) |
| `GameHUD` | thêm `album`, `open_album()`, `album_open()`; `_unhandled_input` kiểm `album_open()` trước `journal_open()` | ✅ **Đã xong (W1.12)**: nút Book rail trái (`GameHUD.gd:154`) + `open_album()/album_open()` (`:871/:892`). `J` **không mở được Album** — chỉ mở Sổ tay; Album đang mở thì `J` đóng Album (`:921-933`); hai panel không bao giờ chồng nhau (`_album_free()`) |
| `JournalPanel` tab "Bộ sưu tập" (`JournalPanel.gd:426`) | dòng cuối: *"Sắp có: trang sách, tem mùa và album sưu tầm."* → thay bằng nút **Mở Album** (giữ nguyên danh sách vật liệu phía trên) | ✅ **Đã xong (`7c8f239`)**: dòng "Sắp có…" đã thành nút **"Mở Album"** thật (`JournalPanel.gd:427`), giữ nguyên danh sách vật liệu phía trên; bấm thì đóng Sổ tay rồi mở Album |

---

## 2. Design tokens

### 2.1 Màu

Bảng dưới là **toàn bộ** màu Album được dùng. Không màu nào ngoài bảng này (trừ màu bậc hiếm lấy từ `rarity.json`).

**Một phát hiện phải nói ngay:** giấy `#b79860` có độ sáng L≈0.334, nên **vàng `#d7ae5f` và xám `#b6aa94` của theme pause gần như vô hình trên giấy** (1.3:1 và 1.2:1). Vì vậy trên giấy chỉ có **hai màu chữ** (mực và mực nhạt); `GOLD`/`MUTED` chỉ được dùng trên **nền tối** (dải son, nút `MenuTheme`, rail đang chọn). Phân cấp trên giấy làm bằng **cỡ chữ + độ đậm**, không bằng màu — đúng như bút mực trên giấy thật.

| Tên | Hex | Vai trò | Tương phản trên `PAGE` |
|---|---|---|---|
| `PAGE` | `#b79860` | mặt giấy — chính là `PAPER` mà `RpgMenuFrame` vẽ | — |
| `PAGE_LIGHT` | `#cbb083` | vùng lưới sáng hơn 4% để ảnh nổi | — |
| `PHOTO_MAT` | `#e9ddc2` | khung giấy trắng của ảnh đã gặp | — |
| `PHOTO_MAT_EMPTY` | `#a68f68` | khung ảnh chưa gặp | — |
| `INK` | `#2b2016` | **chữ chính trên giấy** | **5.8:1** ✔ |
| `INK_SOFT` | `#422e1d` | **chữ phụ, gợi ý vùng, ngày** | **4.7:1** ✔ |
| `RULE` | `#8a7350` | **chỉ nét vẽ**: dòng kẻ, gạch chéo, nét đứt, thanh cuộn. **Không bao giờ là chữ.** | 1.9:1 (nét 1 px, không cần đạt) |
| `WAX` | `#7d2620` | **chỉ hình**: dải bookmark, vòng focus, con dấu, chấm "mới", ruột thanh tiến độ | 3.5:1 ✔ (đồ hoạ cần ≥ 3:1) |
| `WAX_TINT` | `#7d2620` α 0.12 | nền con dấu "ĐỦ BỘ" (chữ `INK` nằm trên) | nền ≈ `#b08a58`, `INK` 5.0:1 ✔ |
| `CREAM` / `GOLD` / `MUTED` / `BAND` | như §1.2 | **chỉ trên nền tối** | `CREAM`/`BAND` 9.8:1 · `CREAM`/`#59402a` 7.8:1 · `GOLD`/`WOOD` 6.8:1 |
| `DIM` | `#040706` | 0.62 | lớp phủ sau khung (giống `JournalPanel.gd:173`) |

Bậc hiếm (chỉ dùng cho chấm 6 px + ru-băng tem, không dùng cho chữ):

| tier | Hex |
|---|---|
| `thuong` | `#e8e8e8` — **không vẽ chấm** (mặc định, tránh nhiễu) |
| `tot` | `#6fcf5a` |
| `hiem` | `#4aa3ff` |
| `quy` | `#b36bff` |
| `huyen_thoai` | `#ffc933` |

### 2.2 Chữ

| Vai trò | Font | Size | Weight | Ghi chú |
|---|---|---|---|---|
| Tiêu đề khung | `Baloo2.ttf` (đã có) | 30 | 700 | "SỔ LƯU NIỆM", giãn chữ 2 (kiểu chữ in hoa) |
| Tiêu đề tab | `Baloo2.ttf` | 22 | 700 | "CÁ", "NHẬT KÝ" |
| Tên mục trong card | Segoe UI (theme) | 15 | 600 | 1 dòng, cắt bằng `…` |
| Meta trong card | Segoe UI | 12 | 400 | "ao làng · ngày 12" |
| Số đếm rail | Segoe UI | 13 | 600 | "3/5", cùng màu `INK` |
| Thân nhật ký | `Baloo2.ttf` + nghiêng nhẹ | 17 | 500 | xem ghi chú dưới |
| Ngày trong nhật ký | Segoe UI | 12 | 600 | cột lề trái, màu `INK_SOFT` |
| Gợi ý / trạng thái | Segoe UI | 13 | 400 | `INK_SOFT` |
| Nút | Segoe UI | 16 | 400 | `MenuTheme.skin` |

**"Chữ viết tay"**: repo chỉ có `Baloo2.ttf`, không có font viết tay. Không tự thêm file font (ràng buộc tài liệu này). Cách làm đạt hiệu quả gần nhất mà **không cần asset mới**:

```gdscript
var hand := FontVariation.new()
hand.base_font = load("res://ui/fonts/Baloo2.ttf")
hand.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.055, 1), Vector2.ZERO) # nghiêng ~3°
hand.spacing_glyph = 0.4
```

Nếu sau này có font viết tay thật (ví dụ một font OFL như "Patrick Hand"), chỉ cần đổi `base_font` — bố cục không đổi. **Cần @ProductSpec duyệt asset font** (§14, Q4).

### 2.3 Khoảng cách, bo góc, bóng

| Token | Giá trị |
|---|---|
| Bậc khoảng cách | 4 · 6 · 8 · 10 · 12 · 16 · 18 · 20 · 24 |
| Bo góc khung | 3 (`MenuTheme.box`) |
| Bo góc card | 2 |
| Bo góc khung ảnh | 1 |
| Bóng ảnh | `shadow_color #000` α 0.22, `size 2`, `offset (0,2)` |
| Đường kẻ nhật ký | 1 px `RULE` α 0.45, mỗi 34 px |
| Vòng focus | 2 px `WAX` + 1 px `CREAM` bên trong |

### 2.4 Bố cục khung (frame-local, gốc trên-trái của khung 1120×648)

```
y 8..74     dải son đậm (RpgMenuFrame tự vẽ)  → chứa hàng tiêu đề 48 px
y 78..570   thân (492 px)                     → rail + trang
y 570..640  dải son đậm dưới                  → dòng gợi ý phím
x 24..224   rail (200)
x 240..1096 trang (856)  → padding 18 → vùng vẽ 820
```

---

## 3. Luồng màn hình

### 3.1 Sơ đồ tổng

```mermaid
flowchart TD
    A["Trong game"] -->|"J"| B["Sổ tay — JournalPanel<br/>3 tab: Đang làm / Đã xong / Bộ sưu tập"]
    B -->|"tab Bộ sưu tập"| C["Danh sách vật liệu<br/>+ nút Mở Album (focus sẵn)"]
    C -->|"Enter / click"| D["AlbumPanel<br/>game tạm dừng"]
    D --> E["Rail 6 mục"]
    E --> F1["Cá"]
    E --> F2["Hoa & cây"]
    E --> F3["Côn trùng"]
    E --> F4["Vật phẩm hang"]
    E --> F5["Tem"]
    E --> F6["Nhật ký"]
    D -->|"nút ở header"| G["Tổng kết mùa<br/>(trang bưu thiếp)"]
    D -->|"Esc / J / nút Đóng"| A
    F1 --> H["Chọn một card<br/>→ dòng chú thích ảnh ở chân trang"]
    F2 --> H
    F3 --> H
    F4 --> H
    F5 --> H
    G -->|"Sang mùa mới / Xem lại sổ"| E
```

### 3.2 Vòng đời một mục (UI nhìn thấy gì)

```mermaid
stateDiagram-v2
    [*] --> ChuaGap: album.json có mục, save chưa có khoá
    ChuaGap --> MoiHomNay: album_see lần đầu, day == hôm nay
    MoiHomNay --> DaGap: rời tab / đóng Album (chỉ trong phiên)
    ChuaGap --> DaGap: mở Album lần sau khi đã gặp từ hôm trước
    DaGap --> DaGap: album_see lần sau (không đổi day)
    note right of ChuaGap
        khung ảnh trống + "?" + gợi ý vùng
        không có tên, không có ngày
    end note
    note right of MoiHomNay
        ảnh hiện + con dấu sáp đỏ
        rơi ảnh 0.22 s, không lặp
    end note
    note right of DaGap
        ảnh + tên + "nơi gặp · ngày"
    end note
```

Điểm quan trọng: **"mới" là trạng thái của phiên, không phải của save.** Nó suy ra từ `entry.day == day hôm nay`, nên không cần thêm khoá state nào (§14, Q1).

### 3.3 Mở / đóng và cổng chặn

```mermaid
sequenceDiagram
    participant P as Người chơi
    participant HUD as GameHUD
    participant G as SceneRebuilder
    participant A as AlbumPanel
    participant M as AlbumModel (thuần)
    participant S as service

    P->>HUD: J → Sổ tay → Mở Album
    HUD->>G: _ui_menu_active()?
    alt đang hội thoại / câu đố / súng sơn / shop / map
        G-->>HUD: true
        HUD-->>P: không mở (im lặng, không toast)
    else rảnh
        G-->>HUD: false
        HUD->>A: new() + open(game, hud)
        A->>S: đọc state (không request)
        A->>M: build(state, album, diary, seasons, day)
        M-->>A: tabs + diary + season
        A-->>P: khung giấy + rail + tab mặc định
        P->>A: Esc / J / X
        A-->>HUD: closed
        HUD->>G: _capture_mouse()
    end
```

Luật cứng:
- Album **chỉ đọc** — với đúng một ngoại lệ đã có trong code: mở panel gọi `album_tem_sync` một lần (`AlbumPanel.gd:220`) để dán tem khai sổ và suy ra tem mốc; ngoài 호출 đó không có `service.request` ghi nào phát ra từ UI (§9.5).
- Build model **một lần lúc mở** (`_load_state()` chạy trong `open()`); panel đang pause nên state không đổi trong lúc mở.
- Đóng bằng `Esc`, `J`, hoặc nút **"Đóng"** ở dải header (`AlbumPanel.gd:333`) — cả ba đường đều chặn input không cho xuống tầng dưới.
- Không mở khi `_ui_menu_active()` đã true → **không toast, không rung**, đúng AC-05.6.

### 3.4 Tổng kết mùa tự mở một lần

```mermaid
flowchart LR
    A["season_roll đổi season/id"] --> B["AlbumModel.build trả season"]
    B --> C{"season.fresh<br/>(hoặc settings.cfg<br/>album/seen_season != id)"}
    C -->|"chưa xem"| D["Mở Album → trang Tổng kết mùa<br/>thay vì tab Cá"]
    C -->|"đã xem"| E["Mở Album → tab Cá"]
    D --> F["Ghi album/seen_season = id<br/>(user://settings.cfg)"]
```

Nếu Architect không muốn thêm `season.fresh` vào model, fallback **không đụng schema**: ghi `album/seen_season` vào `user://settings.cfg` (UI-local, không phải save state, mất cũng không sao). Đây là phương án tôi đề nghị mặc định.

---

## 4. Khung màn hình

### 4.1 Kích thước

| Phần | Giá trị |
|---|---|
| Khung | **1120 × 648**, canh giữa (`CenterContainer` trên `ColorRect` phủ `DIM` α 0.62) |
| Rail | 200 × 492, x = 24 |
| Trang | 856 × 492, x = 240 |
| Vùng vẽ trong trang | 820 × 426 (sau header 44 + 8 + padding 18) |
| Lưới | 4 cột × 190 px, gap 20 → 820 chính xác |
| Hàng | card 182 cao, gap 20 → 2 hàng = 384 ≤ 426 ✔ |
| Card | 190 × 182 (khung ảnh 172 × 132, ảnh 160 × 120) |

**Không tab nào phải cuộn ở 1280×720**: nhóm đông nhất (Vật phẩm hang) có 8 mục = đúng 2 hàng. Nếu bảng dữ liệu lớn lên quá 8 mục, lưới cuộn dọc (giữ nguyên số cột) — không đổi bố cục.

### 4.2 ASCII khung

```
1280 × 720
┌──────────────────────────────────────────────────────────────────────────────┐
│  ░░ lớp phủ tối 62% ░░                                                       │
│   ┌────────────────────────────────────────────────────────────────────┐     │ 1120 × 648
│   │  SỔ LƯU NIỆM          Mùa hè năm ấy · ngày 12/35    [Tổng kết] [X] │     │ 48
│   ├────────────────────────────────────────────────────────────────────┤     │
│   │ ┌──────────────┐  ┌──────────────────────────────────────────────┐ │     │
│   │ │ ▸ Cá     3/5│  │  CÁ                              3/5  ▓▓▓▓░░  │ │     │ 44
│   │ │   Hoa    7/7│  │ ──────────────────────────────────────────── │ │     │
│   │ │   Côn trùng  │  │ ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐  │ │     │
│   │ │        2/5   │  │ │  ảnh   │ │  ảnh   │ │   ?    │ │  ảnh   │  │ │     │
│   │ │   Hang   4/8 │  │ │        │ │        │ │        │ │        │  │ │     │
│   │ │   Tem    1/8 │  │ │ Cá rô  │ │ Cá diếc│ │ ven    │ │ Cá trê │  │ │     │
│   │ │   Nhật ký    │  │ └────────┘ └────────┘ └────────┘ └────────┘  │ │     │
│   │ │              │  │ ┌────────┐ ┌────────┐ ┌────────┐ ┌────────┐  │ │     │
│   │ │              │  │ │   ?    │ │   ?    │ │        │ │        │  │ │     │
│   │ │              │  │ │        │ │        │ │        │ │        │  │ │     │
│   │ │              │  │ └────────┘ └────────┘ └────────┘ └────────┘  │ │     │
│   │ │              │  ├──────────────────────────────────────────────┤ │     │
│   │ │  ┌──────────┐│  │ Cá rô đồng · ao làng · ngày 12              │ │     │ 28 chú thích
│   │ │  │ TỔNG KẾT ││  └──────────────────────────────────────────────┘ │     │
│   │ │  └──────────┘│                                                   │     │
│   │ │   17/31 đủ  │                                                   │     │
│   ├────────────────────────────────────────────────────────────────────┤     │
│   │  ←/→ đổi tab · ↑/↓ chọn · Enter xem · Esc đóng                    │     │ 40
│   └────────────────────────────────────────────────────────────────────┘     │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 4.3 Rail — 6 mục + tổng kết

Mỗi mục: `Button` toggle, **200 × 52**, gap 8. Nội dung: icon 20 px (trái) · tên 16 px `INK` · số đếm 13/600 `INK` (phải, cùng màu chữ — phân cấp bằng cỡ, không bằng màu). Mục đang chọn: nền `#59402a`, viền `GOLD`, một dải `WAX` 3 px ở mép trái (như bookmark nhô ra), chữ `CREAM`.

| # | id | Tên | Icon | Đếm |
|---|---|---|---|---|
| 1 | `ca` | Cá | `drop` (HudIcons) | `3/5` |
| 2 | `hoa` | Hoa & cây | `sprout` (`ui/icons/sprout.svg`) | `7/7` |
| 3 | `trung` | Côn trùng | `fireflies` | `2/5` |
| 4 | `hang` | Vật phẩm hang | `poi_cave` | `4/8` |
| 5 | `tem` | Tem | `poi_dot` | `1/8` |
| 6 | `nhat_ky` | Nhật ký | `quest` | số dòng (tối đa 30) |

Chân rail:
- Nút **TỔNG KẾT MÙA** 200 × 40, `MenuTheme.skin`, viền `GOLD`. Có chấm `WAX` 8 px khi mùa này chưa xem.
- Dòng **`17/31` + "đủ bộ"**: số 15/600 `INK` + chữ 12 `INK_SOFT`; khi 31/31 thì thêm con dấu "ĐỦ BỘ" (chữ `INK` trên `WAX_TINT`, viền `WAX`, xoay −8°).

Mục 100% (ví dụ Hoa 7/7): số đếm đậm hơn (600) + một dấu ✓ nhỏ 12 px thay cho số khi hover; **không** đổi màu nền (tránh 6 mục cùng sáng).

---

## 5. Năm tab sưu tập

### 5.1 Quy tắc chung của lưới

| Quy tắc | Giá trị | Lý do |
|---|---|---|
| Số cột | **4** (trừ tab Tem: 3) | 4 × 190 + 3 × 20 = **820** chính xác vùng vẽ |
| Thứ tự | **Thứ tự in sẵn**: `tier` giảm dần (`huyen_thoai → thuong`), hoà thì `id` A→Z | Đây là thứ tự `AlbumRules.entries()` đã trả. **Không** sắp "đã gặp trước". |
| Vì sao không sắp lại | Mục mới hiện ra **tại chỗ đã in**, không đẩy 7 ảnh khác sang ô bên cạnh | Người chơi nhớ *vị trí* ("con cá hiếm ở góc phải hàng 2"); sắp lại phá ký ức đó và làm mỗi lần mở sổ là một lần bỡ ngỡ |
| Hệ quả cần bù | Dưới header có **một dòng trạng thái 13 px** dùng chung: `còn 2 mục` khi chưa đủ, `Đủ bộ rồi! 7/7 …` khi đủ | Không cần bộ lọc "còn thiếu" (thêm nút, thêm trạng thái, thêm phím) |
| Căn lề | Lưới canh trái, không canh giữa | Hàng cuối 1–3 ảnh vẫn thẳng cột với hàng trên |
| Cuộn | Chỉ khi > 8 mục | Hiện tại không tab nào cuộn |
| Hover (chuột) | ảnh nhích lên 2 px, bóng đậm hơn; **không scale** | Scale gây rung khi di chuột qua lưới |
| Focus (phím/tay cầm) | vòng `WAX` 2 px + `CREAM` 1 px, ảnh nhích lên 2 px | Trên giấy vàng, vòng sáng vô hình — phải dùng đỏ son |

### 5.2 Card — "ảnh dán"

**Đã gặp (190 × 182):**

```
 ┌──────────── 190 ────────────┐
 │  ╭──────────────────────╮   │ ← khung giấy PHOTO_MAT 172×132, xoay ±1.2°
 │  │                      │   │
 │  │     ảnh 160 × 120    │   │ ← 4:3, cắt cover, không méo
 │  │                      │   │
 │  ╰──────────────────────╯   │
 │  Cá rô đồng                 │ ← 15/600 INK, 1 dòng, "…"
 │  ao làng · ngày 12       ●  │ ← 12/400 INK_SOFT · chấm bậc hiếm 6px
 └─────────────────────────────┘
```

- Xoay: `[-1.2, +0.8, -0.6, +1.2][i % 4]` — **tất định theo index**, không random mỗi lần vẽ (nếu random, ảnh sẽ "giật" mỗi lần đổi tab).
- Chấm bậc: chỉ vẽ khi `tier != "thuong"`, 6 px, ở góc phải dòng meta.
- Dòng meta: `place · ngày N`. `place` cắt 18 ký tự; nếu rỗng thì chỉ "ngày N".
- Ngày: **ngày trong mùa** ("ngày 12"), không phải `d = 812` của core (§14, Q2).

**Chưa gặp — cùng kích thước, cùng vị trí:**

```
 ┌──────────── 190 ────────────┐
 │  ╭──────────────────────╮   │
 │  │ ░░░░░░░░░░░░░░░░░░░░ │   │ ← nền PHOTO_MAT_EMPTY + gạch chéo 45°
 │  │ ░░░░░░░░  ?  ░░░░░░░░ │   │ ← "?" Baloo2 44, INK_SOFT α .35 (trang trí)
 │  │ ░░░░░░░░░░░░░░░░░░░░ │   │
 │  ╰──────────────────────╯   │
 │                             │ ← KHÔNG có tên (contract: name = "")
 │  ⌐ ven suối ───────────     │ ← 12/400 INK_SOFT, gạch chân RULE nét đứt
 └─────────────────────────────┘
```

- Gạch chéo: `draw_line` 45°, mỗi 10 px, `RULE` α 0.10 — đủ để đọc là "chỗ trống", không đủ để thành hoa văn.
- `tooltip_text` (chuột) và dòng chú thích (phím): `"Chưa gặp · gợi ý: ven suối"`.
- **Tuyệt đối không** hiện tên, mô tả, hay ảnh mờ (blur) của mục chưa gặp — blur vẫn đoán được hình.

**Mục "mới hôm nay":** thêm con dấu sáp `WAX` 12 px ở góc trên-trái khung ảnh (vẽ 2 vòng tròn lệch tâm + một vệt sáng), và khi tab vừa mở, card chạy **một** tween 0.22 s: `scale 1.06 → 1.0`, `rotation +3° → giá trị gốc`, `modulate.a 0 → 1`. Không lặp, không phát sáng.

### 5.3 Tab Cá (5 mục)

```
 CÁ                                              3/5   ▓▓▓▓▓▓░░░░
 ──────────────────────────────────────────────────────────────
 [Cá rô]   [Cá diếc]  [  ?   ]   [Cá trê ]
 [  ?   ]  — hết —
```

- 5 mục → hàng 2 chỉ có 1 card, canh trái.
- Dòng meta dùng `place` thật từ hook: "ao làng", "kênh", "thác nước".
- Gợi ý vùng cho mục chưa gặp lấy từ `entry.hint` (Architect đã đặt trong `album.json`).
- Nhóm này **không** có mục "nhìn thấy" — chỉ có `catch`.

### 5.4 Tab Hoa & cây (7 mục)

```
 HOA & CÂY                                        7/7   ▓▓▓▓▓▓▓▓▓▓  ✓ ĐỦ BỘ
 ──────────────────────────────────────────────────────────────
 [Linh chi] [Lan rừng] [Lúa]     [Rau muống]
 [Cải]      [Bí ngô]   [Xoài]    — hết —
```

- 7 mục = 2 hàng gần đầy. Đây là tab dễ đạt 100% nhất → dùng làm **mẫu thử trạng thái 100%** (§5.8).
- 3 nguồn khác nhau (`vách núi`, `vườn nhà`, `vườn nhà`) nhưng **cùng một tab** — người chơi không cần biết nó đến từ Herbs hay Farming.

### 5.5 Tab Côn trùng (5 mục)

```
 CÔN TRÙNG                                        2/5   ▓▓▓▓░░░░░░
 ──────────────────────────────────────────────────────────────
 [Bướm vàng] [  ?   ]  [Đom đóm]  [  ?   ]
 [  ?   ]    — hết —
 "Nhìn thấy là ghi. Không cần bắt."
```

- Khác biệt duy nhất: dòng meta là `"nhìn thấy · ven suối"`, **không có ngày** (vì `how == "see"` không phải một hành động của người chơi). Nếu model vẫn trả `day`, UI **vẫn hiện ngày** — thống nhất với các tab khác, tránh 2 quy ước.
- Một dòng chú thích 13 px dưới header, chỉ ở tab này: *"Nhìn thấy là ghi. Không cần bắt."* — tránh người chơi đi tìm cơ chế bắt không tồn tại.
- Đom đóm chỉ gặp ban đêm → card đã gặp có nền ảnh hơi xanh (`modulate #cfe0ff` α 0.12) để gợi ký ức "đêm".

### 5.6 Tab Vật phẩm hang (8 mục)

```
 VẬT PHẨM HANG                                    4/8   ▓▓▓▓▓░░░░░
 ──────────────────────────────────────────────────────────────
 [Đá màu]  [Nan tre]  [Sợi gai]  [Trang: Định thân]
 [  ?   ]  [  ?   ]   [  ?   ]   [  ?   ]
 "Mở hòm trong Hang Bí Mật sau thác."
```

- Tab đông nhất → 2 hàng đầy, **vừa khít 426 px**, không cuộn.
- Trang sách (`dinh_than`, `quat_ba_tieu`) là mục `hang` — card của chúng dùng khung ảnh **dọc** (120 × 132 trong khung 172 × 132, canh giữa) để đọc ra "trang giấy" chứ không phải "đồ vật". Đây là ngoại lệ duy nhất về tỉ lệ ảnh.
- Mục `tier` cao (Quý/Huyền thoại) có chấm 6 px — tab này là nơi chấm có tác dụng nhất.

### 5.7 Tab Tem (8 mục) — bố cục riêng

Tem không phải ảnh chụp; nó là **con tem giấy có răng cưa**. Tab này dùng lưới **3 cột** (`assets/data/album.json` đặt `"columns": 3` cho tab `tem`), card tem 240 × 150 (`STAMP_SIZE`, `AlbumPanel.gd:47`) — card lớn hơn card ảnh vì tem phải chứa cả tên lẫn dòng chữ.

**Đối chiếu code (main `98eaf9f`, `AlbumPanel.gd::_draw_stamp()`):**

- **8 tem, cả 8 đều là tem mốc** (`"source": "milestone"`), không phải tem mùa: `tem_khai_so` (mở sổ lần đầu), `tem_ca_dau` (con cá đầu), `tem_hoa_dau`, `tem_vuon_dau` (vụ gặt đầu), `tem_hom_dau` (hòm đầu), `tem_truyen_cay_gao`, `tem_truyen_dinh_thu`, `tem_truyen_soi` (3 tem chuyện — nghe hết một truyện được một tem). Thiết kế cũ ở đây vẽ 6 tem theo 6 mùa; code đã đi theo hướng tem mốc — ghi nhận theo code (Q8, §14).
- 8 tem × 3 cột = **3 hàng** (3 + 3 + 2). Rộng: 3 × 240 + 2 × 20 = 760 ≤ 820 ✔ (canh trái). Cao: 3 × 150 + 2 × 20 = 490 > 426 → lưới **cuộn dọc** (vùng nội dung nằm trong `ScrollContainer`, cuộn ngang tắt — như tab ảnh đông).
- Tem đã dán: ruột `PHOTO_MAT` + nền son pha loãng (`WAX` α 0.12), tên tem 16/600 `INK`, dòng *"đã dán"* 12 px `INK_SOFT` — chữ luôn đạt tương phản, không bao giờ nền màu đặc.
- Tem chưa có: ruột `PHOTO_MAT_EMPTY`, `?` 26 px + dòng *"(chưa có tem)"* 12 px, màu `INK_SOFT`.
- Răng cưa: vẽ bằng `draw_circle` màu giấy ở mỗi 12 px dọc 4 cạnh (đường kính 6) — đúng thiết kế gốc, không cần texture/asset.
- Tem là nhóm duy nhất **100% vẽ bằng code** — không cần asset ảnh.

```
 TEM                                              1/8   ▓▓░░░░░░░░░░
 ──────────────────────────────────────────────────────────────
 ╭┄┄┄┄┄┄┄┄┄┄┄┄┄╮ ╭┄┄┄┄┄┄┄┄┄┄┄┄┄╮ ╭┄┄┄┄┄┄┄┄┄┄┄┄┄╮
 ┊ Tem khai sổ    ┊ ┊ Tem cá đầu    ┊ ┊      ?        ┊
 ┊   đã dán       ┊ ┊   đã dán       ┊ ┊ (chưa có tem)  ┊
 ╰┄┄┄┄┄┄┄┄┄┄┄┄┄╯ ╰┄┄┄┄┄┄┄┄┄┄┄┄╯ ╰┄┄┄┄┄┄┄┄┄┄┄┄╯
 ╭┄┄┄┄┄┄┄┄┄┄┄┄┄╮ ╭┄┄┄┄┄┄┄┄┄┄┄┄┄╮ ╭┄┄┄┄┄┄┄┄┄┄┄┄┄╮
 ┊      ?        ┊ ┊      ?        ┊ ┊      ?        ┊  ← 3 tem chuyện
 ╰┄┄┄┄┄┄┄┄┄┄┄┄╯ ╰┄┄┄┄┄┄┄┄┄┄┄┄╯ ╰┄┄┄┄┄┄┄┄┄┄┄┄╯
 ╭┄┄┄┄┄┄┄┄┄┄╮ ╭┄┄┄┄┄┄┄┄┄┄╮
 ┊      ?        ┊ ┊      ?        ┊                      ← 2 tem cuối
 ╰┄┄┄┄┄┄┄┄┄╯ ╰┄┄┄┄┄┄┄┄┄╯
 "Mỗi cột mốc một con tem. Tem dán vào sổ, không mua được."
```

### 5.8 Trạng thái 100% một tab

Khi `seen == total`:

| Chỗ | Thay đổi |
|---|---|
| Thanh tiến độ header | đầy, ruột `WAX` thay vì `INK_SOFT` |
| Sau số đếm | con dấu **"ĐỦ BỘ"** 12/700, chữ `INK` trên nền `WAX_TINT`, viền `WAX` 1.5 px, xoay −8° |
| Dưới header | một dòng 13 px `INK_SOFT`: *"Đủ bộ rồi! 7/7 loài hoa và cây."* |
| Rail | số đếm đậm 600 + dấu ✓ nhỏ 12 px `WAX` |
| Card | không đổi gì (không tô vàng cả lưới — mất điểm nhấn) |
| Toast | **không** toast khi đạt 100% (chưa có phần thưởng trong phạm vi — xem §14, Q5) |

Khi **toàn bộ 31/31**: dòng chân rail đổi thành `31/31 · ĐỦ BỘ`, và lần mở kế tiếp trang Tổng kết mùa có thêm một dòng "Cả cuốn sổ đã đầy." Không có hiệu ứng pháo giấy (game đã dùng confetti cho combat/finisher — dùng lại sẽ lẫn nghĩa).

---

## 6. Nhật ký

### 6.1 Bố cục trang giấy

```
 NHẬT KÝ                                   Mùa hè năm ấy · 12/35
 ────────────────────────────────────────────────────────────────
  ngày 12   Hôm nay con làm xong 2 việc của làng.            ●
 ────────────────────────────────────────────────────────────────
  ngày 11   Con mở được 1 cái hòm trong hang.
 ────────────────────────────────────────────────────────────────
  ngày 10   ·
 ────────────────────────────────────────────────────────────────
  ngày 09   Bộ sưu tập có thêm 3 mục mới.
 ────────────────────────────────────────────────────────────────
  ngày 08   ·
 ────────────────────────────────────────────────────────────────
  ngày 07   Đứa bạn hàng xóm rủ ra sân bóng.
 ────────────────────────────────────────────────────────────────
            — 5 ngày không ghi gì —
 ────────────────────────────────────────────────────────────────
  ngày 01   Một ngày yên ả ở làng.
 ────────────────────────────────────────────────────────────────
  ░░░ mép giấy rách, dòng cuối mờ dần ░░░
  Sổ giữ 30 ngày gần nhất.
```

| Phần | Giá trị |
|---|---|
| Vùng trang | 820 × 426, `PAGE_LIGHT` |
| Cột ngày | 96 px, chữ 12/600 `INK_SOFT`, canh phải |
| Dòng kẻ | mỗi 34 px, 1 px `RULE` α 0.45 |
| Chữ | 17 px `Baloo2` nghiêng nhẹ, `INK`, tối đa **2 dòng**, dòng 2 cắt `…` |
| Dấu "hôm nay" | chấm `WAX` 6 px cuối dòng đầu tiên |
| Mép dưới | gradient 18 px từ `PAGE_LIGHT` → trong suốt (giấy rách) |

### 6.2 Ngày không chơi — ba mức

`AlbumModel` chỉ trả những ngày **có** chữ. Khoảng trống do UI tự suy từ hiệu số `d` (không cần thêm dữ liệu):

| Khoảng trống | Cách vẽ | Lý do |
|---|---|---|
| **0 ngày** (liền nhau) | hai dòng kề nhau, không gì đặc biệt | bình thường |
| **1–2 ngày** | mỗi ngày một dòng kẻ mờ, cột ngày ghi "ngày N", thân chỉ có "·" | giữ nhịp đọc như sổ tay thật; mắt thấy "hôm đó trống" mà không bị chặn |
| **≥ 3 ngày** | **một** dòng "dấu lặng": `— 6 ngày không ghi gì —`, 13 px nghiêng `INK_SOFT`, canh giữa cột chữ | 12 dòng trống liên tiếp là một bức tường; một dòng tóm tắt giữ được mạch |

Luật thêm: **tối đa 2 dấu lặng trên một màn hình**; dấu lặng không có ngày riêng (nó nói *khoảng*, không nói *ngày*).

### 6.3 Thứ tự và giới hạn

- **Mới nhất trên cùng.** Model đã trả newest-first; UI không đảo lại. Footer ghi *"Càng xuống càng cũ."* (13 px `INK_SOFT`) — người chơi không phải đoán.
- 30 dòng (AC-07.3) → dòng thứ 30 mờ dần ở mép dưới + dòng chân trang *"Sổ giữ 30 ngày gần nhất."* Trung thực, không giả vờ còn trang cũ.
- Cuộn dọc: `ScrollContainer` trong suốt, thanh cuộn 4 px `RULE` α 0.55 (không dùng thanh cuộn theme tối — nó sẽ thành một vệt đen trên giấy).

### 6.4 Trạng thái rỗng

```
 NHẬT KÝ                                   Mùa hè năm ấy · 12/35
 ────────────────────────────────────────────────────────────────
 ────────────────────────────────────────────────────────────────
 ────────────────────────────────────────────────────────────────
                  Cuốn nhật ký còn trắng.
        Ngày mai, sau khi con chơi, trang đầu sẽ có chữ.
 ────────────────────────────────────────────────────────────────
 ────────────────────────────────────────────────────────────────
```

- Vẫn vẽ đủ dòng kẻ (không phải một hộp trống giữa màn hình) — trang giấy trắng **là** trạng thái rỗng đúng nghĩa.
- Câu chữ 16 px `INK_SOFT`, canh giữa, không có nút bấm (không có gì để bấm).

---

## 7. Tổng kết mùa

### 7.1 Bố cục — một tấm bưu thiếp dán vào trang

```
 ┌──────────────────── trang 856 × 492 ────────────────────┐
 │                                                          │
 │      ╭──────────── 720 × 440, xoay −1° ────────────╮     │
 │      │  ╭──────╮                                   │     │
 │      │  │  ☀   │   MÙA HÈ NĂM ẤY                   │     │
 │      │  │ tem  │   35 ngày · con chơi 12 ngày      │     │
 │      │  ╰──────╯   ─────────────────────────────   │     │
 │      │                                              │     │
 │      │   Việc làng làm được        4                │     │
 │      │   Xu kiếm được            320                │     │
 │      │   Mục sổ mới                6                │     │
 │      │   ─────────────────────────────────────      │     │
 │      │   Cá nặng nhất     Cá chép · 2,4 kg          │     │
 │      │   Đua tốt nhất     Nhì · đua thuyền          │     │
 │      │   ─────────────────────────────────────      │     │
 │      │   Mùa trước: 3 việc · 210 xu · 4 mục  ↑     │     │
 │      │                                              │     │
 │      │              [ Xem lại sổ ]  [ Sang mùa mới ]│     │
 │      ╰──────────────────────────────────────────────╯     │
 │                                                          │
 └──────────────────────────────────────────────────────────┘
```

| Phần | Chi tiết |
|---|---|
| Nền | `PHOTO_MAT` (giấy trắng ngà) + bóng 4 px + xoay −1° |
| Tem mùa | 88 × 88, răng cưa như §5.7, màu theo mùa, chữ tắt của mùa |
| Tiêu đề | `Baloo2` 26/700 `INK` |
| Dòng phụ | 14 `INK_SOFT` |
| Bảng số | 3 dòng, nhãn 15 `INK_SOFT` trái · số 17/600 `INK` phải, `tabular` (dùng `Label` + `custom_minimum_size` cột, không cần font số) |
| Kỷ niệm | 2 dòng, chỉ hiện khi có dữ liệu; thiếu thì bỏ cả dòng, **không** ghi "—" |
| Mùa trước | 1 dòng 13 `INK_SOFT` + mũi tên `↑/↓/=` so với mùa này; chỉ hiện khi `season.prev != {}` |
| Nút | `Xem lại sổ` (đóng trang, về tab trước) · `Sang mùa mới` (đóng Album) |

### 7.2 Trạng thái

| Tình huống | Hiển thị |
|---|---|
| Mùa đầu tiên (`prev == {}`) | không có dòng "Mùa trước" |
| 0 mục album, 0 việc, 0 xu | bảng số hiện `0` bình thường, **không** chia cho 0, không có "NaN%" |
| Chưa chơi ngày nào trong mùa | dòng phụ: *"Mùa này con chưa ghé làng."* + nút duy nhất `Về làng` |
| Đạt 31/31 | thêm dòng 13/600 `INK`: *"Cả cuốn sổ đã đầy."* |
| Mở lại nhiều lần | không tự mở lại (§3.4); vào từ nút chân rail |

---

## 8. Đủ trạng thái — bảng kiểm

Mỗi dòng là một trạng thái **phải nhìn thấy được** khi review, không phải suy luận.

| # | Trạng thái | Màn hình | Hiển thị | Nguồn | Kiểm bằng |
|---|---|---|---|---|---|
| S1 | **Loading** lần đầu | Album | khung + rail xám 6 vạch + 8 khung ảnh xám + "Đang lật sổ…" 13 px; tối đa 1.5 s | `ResourceLoader.load_threaded_request` cho ảnh của tab đang mở | mở lần đầu, chụp trong 300 ms |
| S2 | **Rỗng — chưa gặp mục nào** | mỗi tab | lưới khung trống đầy đủ + 1 dòng gợi ý đầu trang ("Ra ao làng buổi sáng thử nhé.") | `seen == 0, total > 0` | save mới, mở tab Cá |
| S3 | **Rỗng — nhóm không có mục** | tab | *"Nhóm này chưa có mục nào."* + khung giấy trống, không lưới | `total == 0` | sửa `album.json` tạm (test) |
| S4 | **Lỗi — thiếu `album.json`** | toàn Album | modal giấy: *"Không mở được cuốn sổ."* + `Thử lại` / `Đóng`; rail vô hiệu | `DataStore.table("album")` rỗng | đổi tên file tạm (test) |
| S5 | **Lỗi — thiếu 1 ảnh** | card | khung ảnh có góc giấy rách + icon `close` 20 px; **tên và ngày vẫn hiện** | `ResourceLoader.exists("res://assets/…")` false | xoá 1 png (test) |
| S6 | **Lỗi — thiếu cả gói ảnh** | tab | banner 1 dòng trên lưới: *"Chưa có gói ảnh. Sổ vẫn đọc được tên."* + `Thử lại`; lưới vẫn vẽ đủ | 0/31 ảnh load được | chạy với `assets/` rỗng |
| S7 | **Mục mới hôm nay** | card | con dấu sáp 12 px + rơi ảnh 0.22 s (một lần) | `entry.day == day` | câu 1 con cá mới, mở Album |
| S8 | **Toast mục mới** | HUD | toast hiện có (`_toast`, 2.6 s) — **không** panel mới; chấm đỏ trên nút Sổ tay | `Events.toast` từ `album_see` | câu cá lần đầu |
| S9 | **100% một tab** | tab | §5.8 | `seen == total` | nạp state 7/7 |
| S10 | **100% toàn bộ** | rail | `31/31 · ĐỦ BỘ` | `completion() == 1000‰` | nạp state đủ |
| S11 | **Nhật ký rỗng** | Nhật ký | §6.4 | `diary == []` | save mới |
| S12 | **Ngày trống 1–2** | Nhật ký | dòng kẻ mờ + "·" | hiệu số `d` | state 3 ngày có/không/có |
| S13 | **Ngày trống ≥ 3** | Nhật ký | dấu lặng | hiệu số `d` | state cách 10 ngày |
| S14 | **Save v4 vừa migrate** | Album | mở bình thường, 0 mục, không lỗi | `CoreState.upgrade` | chạy save v4 |
| S15 | **Tổng kết mùa lần đầu** | Tổng kết | không có "Mùa trước" | `season.prev == {}` | mùa 1 |
| S16 | **Tổng kết tự mở** | Album | mở vào trang tổng kết, có chấm trên nút | `seen_season != id` | đổi mùa (test) |
| S17 | **Không mở khi đang bận** | HUD | không gì xảy ra | `_ui_menu_active()` | mở Album giữa hội thoại |
| S18 | **Esc / J khi đang mở** | Album | đóng, nhả pause, chuột về game | `_unhandled_input` | bấm cả hai |

---

## 9. Thành phần Godot

### 9.1 Cây node đề xuất

Khuyến nghị **dựng bằng code** (như `JournalPanel` / `MapPanel`), đặt tên node theo bảng dưới. Nếu team muốn `.tscn`, giữ **đúng cây này** và đặt ở `game/ui/album/AlbumScreen.tscn`.

```
AlbumPanel                    Control  (full-rect, PROCESS_MODE_ALWAYS)
├─ Dim                        ColorRect   DIM α .62, MOUSE_FILTER_STOP
├─ Center                     CenterContainer
│  └─ AlbumFrame              RpgMenuFrame   1120 × 648
│     └─ Column               VBoxContainer  sep 12
│        ├─ Header            HBoxContainer  48
│        │  ├─ Title          Label  "SỔ LƯU NIỆM"
│        │  ├─ SeasonChip     Label  "Mùa hè năm ấy · ngày 12/35"
│        │  ├─ SummaryButton  Button "Tổng kết"  (+ NewDot)
│        │  └─ CloseButton    Button "Đóng"
│        ├─ Body              HBoxContainer  EXPAND
│        │  ├─ AlbumRail      VBoxContainer  200
│        │  │  ├─ RailItem ×6        Button (toggle)
│        │  │  ├─ Spacer
│        │  │  ├─ SummaryButton      Button
│        │  │  └─ TotalLabel         Label "17/31"
│        │  ├─ AlbumTab       Control  856 × 492        (3 view dùng CHUNG chỗ này)
│        │  │  ├─ TabHeader   HBoxContainer  44
│        │  │  │  ├─ TabTitle  Label
│        │  │  │  ├─ Count     Label "3/5"
│        │  │  │  ├─ Progress  ProgressBar (custom draw)  160 × 6
│        │  │  │  └─ Badge     Label "ĐỦ BỘ" (ẩn)
│        │  │  ├─ Grid        GridContainer  columns 4, sep 20
│        │  │  │  └─ EntryCard ×N     Button (flat, custom _draw)
│        │  │  ├─ Banner      PanelContainer (ẩn)  — S6
│        │  │  └─ Caption     Label  28  — "Cá rô đồng · ao làng · ngày 12"
│        │  ├─ DiaryPage      Control  856 × 492 (ẩn)
│        │  │  └─ Scroll      ScrollContainer
│        │  │     └─ RuledPage  Control (custom _draw dòng kẻ)
│        │  │        └─ Line ×N  HBoxContainer [DayLabel, TextLabel]
│        │  └─ SeasonPage     Control  856 × 492 (ẩn)
│        │     └─ Postcard    PanelContainer  720 × 440, rotate −1°
│        │        ├─ Stamp    Control (custom _draw răng cưa)
│        │        ├─ Title / Sub  Label
│        │        ├─ Stats    GridContainer 2 cột
│        │        ├─ Memories VBoxContainer
│        │        ├─ PrevLine Label (ẩn)
│        │        └─ Buttons  HBoxContainer
│        └─ Footer            Label  40  — gợi ý phím
```

Tab Tem dùng `Grid` với `columns = 3` và `StampCard` thay `EntryCard` — **cùng một `AlbumTab`**, chỉ đổi factory. Không tách scene riêng cho 5 tab: chúng chỉ khác dữ liệu và số cột.

### 9.2 Bảng file

| File | Kiểu | Trách nhiệm | Ghi chú |
|---|---|---|---|
| `game/ui/album/AlbumPanel.gd` | `Control` | mở/đóng, pause, build model 1 lần, chuyển view (tab / nhật ký / tổng kết), focus | theo khuôn `JournalPanel.open()` |
| `game/ui/album/AlbumRail.gd` | `VBoxContainer` | 6 mục + tổng kết + tổng số | phát `tab_selected` |
| `game/ui/album/AlbumTab.gd` | `Control` | header + lưới + banner + chú thích | nhận `tab` từ model |
| `game/ui/album/EntryCard.gd` | `Button` | 1 ảnh dán; `_draw` khung, xoay, gạch chéo, `?`, dấu sáp | 190 × 182 |
| `game/ui/album/StampCard.gd` | `Button` | 1 con tem; `_draw` răng cưa | 240 × 150 |
| `game/ui/album/DiaryPage.gd` | `Control` | trang kẻ dòng, dấu lặng, mép rách | đọc `model.diary` |
| `game/ui/album/SeasonPage.gd` | `Control` | bưu thiếp tổng kết | đọc `model.season` |
| `game/ui/AlbumModel.gd` | thuần | **của @Architect/SWE** — UI chỉ đọc | đã có trong TECH-DESIGN §4.8 |
| `GameHUD.gd` (sửa) | | ✅ đã làm (W1.12): `album`, `open_album()`, `album_open()`, nút Book + nhánh `J` | ~20 dòng |
| `SceneRebuilder.gd` (sửa) | | ✅ đã làm (`bf7f431`): `_ui_menu_active()` thêm `album_open()` | 1 dòng |
| `JournalPanel.gd` (sửa) | | ✅ đã làm (`7c8f239`): dòng "Sắp có…" thành nút **Mở Album** | ~12 dòng |

**Không** tạo `assets/album/` mới nếu tránh được: đặt ảnh ở `assets/ui/album/` để thừa hưởng import **lossless** (CLAUDE.md: chỉ `assets/ui`, `assets/map`, `assets/textures` giữ lossless) và không phải thêm thư mục vào allowlist. Nếu Architect giữ `assets/album/` như TECH-DESIGN §4.2, phải đặt `.import` lossless cho cả thư mục — nếu không ảnh 2D sẽ bị nén VRAM và nhoè ở 190 px.

### 9.3 Signal

| Nguồn | Signal | Tham số | Ai nghe |
|---|---|---|---|
| `AlbumPanel` | `closed` | — | `GameHUD` (nhả chuột, xoá tham chiếu) |
| `AlbumPanel` | `tab_changed` | `id: String` | (chỉ nội bộ / test) |
| `AlbumRail` | `tab_selected` | `id: String` | `AlbumPanel` |
| `AlbumRail` | `summary_pressed` | — | `AlbumPanel` |
| `AlbumTab` | `card_focused` | `group: String, id: String` | `AlbumPanel` → cập nhật `Caption` |
| `AlbumTab` | `card_activated` | `group: String, id: String` | `AlbumPanel` (dự phòng: mở ảnh lớn) |
| `EntryCard` | `pressed` | `group: String, id: String` | `AlbumTab` |
| `DiaryPage` | — | — | chỉ đọc |
| `SeasonPage` | `dismissed` | `to_new_season: bool` | `AlbumPanel` |

**Không** có signal nào đi ngược lên `SceneRebuilder` hay `service`. UI là lá cuối của cây.

### 9.4 Contract dữ liệu — UI cần gì

UI **không** đọc `CoreState`, **không** ghép câu, **không** đọc `album.json`/`diary.json`. Nó chỉ nhận đầu ra của:

```gdscript
AlbumModel.build(state, album, diary, seasons, day) -> Dictionary
```

Theo đúng TECH-DESIGN §4.8, cộng **4 đề nghị bổ sung** (không đổi schema, chỉ thêm trường dẫn xuất — xem §14):

| # | UI cần | Vì sao | Nếu không có, UI làm gì |
|---|---|---|---|
| **A1** | `diary[i].label: String` — "Mùa hè năm ấy · ngày 12" | `d = 812` là chỉ số ngày core, vô nghĩa với người chơi. UI không được tự tính (nó không có `epoch_day`) | fallback: UI preload `seasons.json` và tự tính `(d - epoch_day) % length_days + 1` — **sai khi save cũ hơn 1 mùa** |
| **A2** | `diary[i].sid: String` (id mùa của dòng đó) | để vẽ dải "— Mùa hè năm ấy —" khi nhật ký bắc qua 2 mùa | fallback: bỏ dải mùa, chỉ hiện ngày (mất ngữ cảnh) |
| **A3** | `season.best: {fish: {name, kg}, race: {name, rank}}` | trang tổng kết cần 2 dòng "kỷ niệm"; TECH-DESIGN §4.9 nói có nhưng §4.8 chưa có trong schema | fallback: bỏ 2 dòng, trang vẫn đủ nghĩa |
| **A4** | `season.fresh: bool` (mùa vừa đổi, chưa xem tổng kết) | §3.4 | fallback mặc định: `user://settings.cfg` `album/seen_season` |

Những gì contract **đã đủ** và UI dựa vào:

- `tabs[i].entries[j].name == ""` khi chưa gặp → UI **không được** tự điền tên. Đây là ràng buộc bảo mật-nội-dung, không phải chi tiết hiển thị.
- `art` là khoá tương đối; UI ghép đường dẫn, thiếu file → S5/S6.
- `diary` đã sắp mới nhất trước; `text` đã ghép sẵn câu.
- `completion().permille` dùng cho thanh tiến độ (0..1000), không tự chia.

### 9.5 Những gì UI **không** làm

- Không gọi `service.request` — kể cả "đánh dấu đã xem". Trạng thái "mới" là của phiên.
- Không ghi `core.data`, không sửa `profile/album`, không `queue_free` node của hệ thống khác.
- Không tự đặt tên mục, không dịch `tier`, không đếm lại `total` (dùng `completion`).
- Không tự đổi thứ tự lưới (§5.1), không ẩn mục chưa gặp khỏi lưới.
- Không pause/không resume game ngoài cặp `paused = true/false` trong `open()`/`close()`.

---

## 10. Bàn phím & tay cầm

### 10.1 Bảng phím

| Hành động | Bàn phím | Tay cầm | Ghi chú |
|---|---|---|---|
| Mở Album | **nút Book** rail trái (`GameHUD.gd:154`) **hoặc** Sổ tay → Bộ sưu tập → nút **"Mở Album"** (`7c8f239`) | — | `J` **không mở** được Album — `J` chỉ mở Sổ tay và đóng Album khi Album đang mở (§0.2); không thêm hotkey toàn cục |
| Đóng | `Esc` · `J` · nút "Đóng" | `B` · `Start` | `J` phải `set_input_as_handled()` để `GameHUD` không mở lại Sổ tay |
| Đổi tab | `←` `→` · `A` `D` · `1…6` | `LB` / `RB` · `D-pad ←→` | `1…6` = thứ tự rail |
| Di chuyển trong lưới | `↑` `↓` `←` `→` · `W` `A` `S` `D` | `D-pad` / stick trái | trái/phải hết hàng thì sang card kế (wrap trong tab) |
| Chọn card | `Enter` · `Space` | `A` | cập nhật dòng chú thích; **không** mở màn mới |
| Tổng kết mùa | `T` (chỉ khi Album mở) | `Y` | `T` ngoài game là phím khác — an toàn vì Album đang pause |
| Cuộn nhật ký | `PageUp/PageDown` · `↑↓` | `D-pad ↑↓` | |

Lý do dùng `ui_left/right` **và** `move_*`: cây game đang pause nên `PlayerController` không chạy; nghe cả hai làm chuột phím nào cũng được, và người chơi không phải học lại.

**Giới hạn phải nói rõ:** game hiện **không có điều hướng menu bằng tay cầm** — mọi nút HUD/Sổ tay là chuột hoặc phím, `JournalPanel` đặt `FOCUS_NONE` khắp nơi. Album làm đúng phần của nó (focus + D-pad + LB/RB), nhưng để **mở được** bằng tay cầm thì `JournalPanel` cũng phải có focus. Đó là một việc nhỏ nhưng ngoài phạm vi W2 → ghi là **nợ**, không giả vờ đã có. Trên Android, đường vào là chạm, không cần tay cầm.

### 10.2 Focus — chỗ dễ sai nhất

`JournalPanel` hiện đặt `focus_mode = FOCUS_NONE` cho **mọi** nút (`JournalPanel.gd:198, 209, 318`) — nghĩa là hôm nay Sổ tay **không dùng được bằng bàn phím**. Album không lặp lại lỗi đó:

| Phần tử | `focus_mode` | Vòng focus |
|---|---|---|
| Rail item | `ALL` | viền `WAX` 2 px + dải son trái 3 px |
| EntryCard / StampCard | `ALL` | `WAX` 2 px + `CREAM` 1 px, ảnh nhích lên 2 px |
| Nút header / footer | `ALL` | như rail |
| `Dim` | `IGNORE` | — |

Luật:
1. **Focus mặc định khi mở**: card đầu tiên của tab (hoặc nút "Mở Album" nếu vào từ Sổ tay).
2. **Nhớ focus theo tab**: rời tab Cá ở card 3, quay lại vẫn card 3. Lưu trong `AlbumPanel` (`_focus_memo: Dictionary`), không lưu vào save.
3. **Focus không được ra ngoài panel**: `focus_neighbor_*` nối vòng trong lưới; rail ↔ lưới bằng `←/→` ở mép.
4. **Không có focus ẩn**: nếu cửa sổ mất focus, vẽ lại vòng ở trạng thái α 0.5 (không biến mất, để người chơi biết mình đang ở đâu).

### 10.3 Chuột và cảm ứng

- Chuột: hover nhích 2 px; tooltip cho card chưa gặp ("Chưa gặp · gợi ý: ven suối"); click = chọn.
- Cảm ứng: tap = chọn (không double-tap). Vùng chạm của card là **cả 190 × 182** (không chỉ ảnh), rail 200 × 52 — đều ≥ 44 px.
- Không dùng swipe ngang để đổi tab (xung đột với cuộn dọc và với thao tác kéo bản đồ đã quen).
- Không có long-press (không có hành động phụ nào cần nó).

---

## 11. Responsive

### 11.1 Ma trận độ phân giải repo đang hỗ trợ

| Thiết bị / cửa sổ | Điểm ảnh | Tỉ lệ | Logical sau stretch | Cách hiển thị |
|---|---|---|---|---|
| Base | 1280 × 720 | 16:9 | 1280 × 720 | chuẩn — mọi số ở tài liệu này |
| Cửa sổ mặc định | 1920 × 1080 | 16:9 | 1280 × 720 (×1.5) | scale đều |
| QHD | 2560 × 1440 | 16:9 | 1280 × 720 (×2) | scale đều |
| Ultrawide (máy người dùng) | 3440 × 1440 | 2.39 | 1280 × 720 | **viền đen 2 bên** (aspect `keep`) — panel vẫn canh giữa, không bị kéo |
| Điện thoại landscape | 2400 × 1080 | 2.22 | 1280 × 720 | viền đen 2 bên; 13 px logical ≈ 24 px vật lý — đọc được |
| Máy tính bảng 4:3 | 1024 × 768 | 4:3 | 1280 × 720 | viền đen trên/dưới |

Kết luận: **không cần breakpoint nào ở cấu hình hiện tại.** Panel 1120 × 648 luôn vừa 1280 × 720 với lề 80 / 36.

### 11.2 Chế độ `compact` (phòng xa)

Chỉ bật khi `get_viewport_rect().size.y < 660` **hoặc** ai đó đổi `stretch/aspect` sang `expand` khiến logical width < 1180:

| Thay đổi | Giá trị |
|---|---|
| Khung | 960 × 600 (thay 1120 × 648) |
| Rail | **64 px, chỉ icon** (tên hiện trong tooltip); số đếm thành badge 18 px góc phải icon |
| Lưới | **3 cột** × 190, gap 16 → 3×190 + 2×16 = 602 ≤ vùng 656 |
| Tem | 2 cột × 240 |
| Header | 40 px, tiêu đề 24 |
| Footer | 32 px, chỉ "Esc đóng" |
| Card | giữ 190 × 182 (không thu nhỏ — chữ 15 px không được nhỏ hơn) |

### 11.3 Luật bất biến

1. **Lề an toàn 24 px** quanh khung, kể cả trên máy có thanh gesture (Android).
2. **Không chữ nào < 13 px logical** (≈24 px vật lý ở 2400 px ngang).
3. **Không vùng chạm nào < 44 × 44** logical.
4. **Không cuộn ngang** ở bất kỳ cấu hình nào.
5. Card **không** co giãn theo cửa sổ — số cột đổi, kích thước card thì không (giữ nhịp đọc và tỉ lệ ảnh 4:3).

---

## 12. Motion và âm thanh

| Việc | Thời lượng | Easing | Chi tiết |
|---|---|---|---|
| Mở Album | 160 ms | `ease_out` | khung `scale 0.98 → 1.0` + `modulate.a 0 → 1`; **không** trượt từ cạnh |
| Đổi tab | 120 ms | `ease_out` | trang cũ α → 0, trang mới α 0 → 1 + nhích 4 px từ trái |
| Ảnh mới rơi | 220 ms | `back_out` nhẹ | `scale 1.06 → 1.0`, `rotation +3° → gốc` |
| Hover card | 90 ms | `linear` | nhích lên 2 px |
| Focus card | 90 ms | `linear` | vẽ vòng, không animate vị trí |
| Trang tổng kết | 240 ms | `ease_out` | bưu thiếp `scale 1.04 → 1.0`, `rotation 0 → −1°` |
| Đóng | 120 ms | `ease_in` | α → 0, rồi `queue_free` |

Không dùng: lật trang 3D, particle, confetti, âm thanh riêng cho từng card.

Âm thanh: dùng lại `ui_open` khi mở, `ui_click` khi đổi tab/chọn card (đã có trong `game.audio`). **Không** thêm sfx mới — tránh phải sinh asset.

---

## 13. Accessibility — sự thật trong Godot 4.7

Godot **không có** ARIA, không có screen-reader bridge cho Control. Vì vậy "accessibility" ở đây là 5 thứ kiểm được:

| Tiêu chí | Cách đạt | Cách kiểm |
|---|---|---|
| **Tương phản** | `INK #2b2016` / `PAGE #b79860` = **5.8:1**; `INK_SOFT #422e1d` / `PAGE` = **4.7:1**; `INK` / `PAGE_LIGHT` = **7.6:1**; `CREAM` / `BAND` = **9.8:1**; `CREAM` / `#59402a` (rail chọn) = **7.8:1**; `GOLD` / `WOOD` (nút) = **6.8:1**; `WAX` (hình) / `PAGE` = **3.5:1**. **Không** dùng `GOLD #d7ae5f` (1.3:1) hay `MUTED #b6aa94` (1.2:1) làm chữ trên giấy — đây là lỗi dễ mắc nhất khi tái dùng theme pause | tính bằng công thức WCAG trên hex, ghi vào PR |
| **Bàn phím** | §10.2 — mọi hành động có đường phím, focus nhìn thấy | đi hết màn hình chỉ bằng phím, không chuột |
| **Không phụ thuộc màu** | bậc hiếm có **chấm + tooltip chữ** ("Hiếm"); mục mới có **con dấu + chú thích**; 100% có **chữ "ĐỦ BỘ"**, không chỉ đổi màu thanh | chụp ảnh xám (grayscale) vẫn phân biệt được |
| **Văn bản thay thế** | mỗi card có `tooltip_text` đầy đủ ("Cá rô đồng · ao làng · ngày 12" / "Chưa gặp · gợi ý: ven suối") | hover từng card |
| **Giảm chuyển động** | mọi tween ≤ 240 ms và không lặp; không có animation nền | nhìn 10 s, không thấy gì động khi đứng yên |

Điều **không** làm được và phải nói rõ: không có đọc màn hình; không có `aria-label`. Nếu sau này cần, đó là một dự án riêng (Godot accessibility plugin), không phải việc của W2.

---

## 14. Cần chốt

| # | Việc | Ai chốt | Mặc định tôi đã chọn | Ảnh hưởng nếu khác |
|---|---|---|---|---|
| **Q1** | "Mục mới" xác định bằng `entry.day == day` (không thêm state) hay bằng cờ `new` lưu trong save? | @Architect | `day == day` | Nếu cần "mới đến khi xem", phải thêm 1 khoá `profile/album/last_open` + migration; UI đổi 1 dòng |
| **Q2** | `diary[i].label` + `sid` (A1, A2) | @Architect | UI tự tính từ `seasons.json` | Nếu save cũ hơn 1 mùa, ngày hiển thị sai — nên thêm vào model |
| **Q3** | `season.best` (A3) trong schema §4.8 | @Architect | bỏ 2 dòng kỷ niệm | Trang tổng kết mất phần "kỷ niệm", vẫn đủ |
| **Q4** | Font viết tay thật cho nhật ký (asset mới, OFL) | @ProductSpec | nghiêng `Baloo2` bằng `FontVariation` | Cần 1 file font + 1 dòng `base_font` |
| **Q5** | Phần thưởng khi đủ bộ (spec §4 có, PRD không đưa vào W2) | @ProductSpec | **không** thưởng, không toast 100% | Nếu có thưởng, thêm 1 dòng ở §5.8 và 1 action |
| **Q6** | Ảnh ở `assets/ui/album/` (lossless sẵn) hay `assets/album/` (TECH-DESIGN §4.2) | @Architect | `assets/ui/album/` | Nếu giữ `assets/album/`, phải set import lossless cho thư mục |
| **Q7** | Tổng kết mùa tự mở: `season.fresh` (save) hay `settings.cfg` (UI-local) | @Architect | `settings.cfg` | Không ảnh hưởng UI, chỉ 1 chỗ đọc |
| **Q8** | 3 điểm nội dung ở TECH-DESIGN §4.1 (côn trùng = nhìn thấy, tem = 6 mùa, không có "ảnh chụp") | @ProductSpec | **Code đã đi trước**: thực tế là **8 tem mốc**, không phải 6 tem mùa (`album.json`, §5.7 đã sửa theo); côn trùng = nhìn thấy đúng thiết kế | Đổi số mục → đổi số đếm, không đổi bố cục — đã giữ đúng: 8 tem, 3 cột, bố cục không đổi |

Câu hỏi **không** cần chốt (tôi đã quyết theo mặc định hợp lý): 4 cột, rail dọc, 6 tab, thứ tự in sẵn, nhật ký mới-nhất-trên, không hotkey mới, không `.tscn`.

---

## 15. Checklist bàn giao cho @SWE-Builder

Thứ tự làm — mỗi bước phải xong trước bước sau:

1. `AlbumModel.build()` theo TECH-DESIGN §4.8 (+ A1–A4 nếu Architect đồng ý) và test `tests/ui/test_album_model.gd`.
2. ✅ **Đã làm** (W1.12 + `bf7f431`): khung panel + pause + `closed` + `_ui_menu_active()` coi Album đang mở là UI menu (có test khoá).
3. ✅ **Đã làm** (W1.12 + `7c8f239`): `GameHUD.open_album()/album_open()` + nút Book + nhánh `J` (J đóng Album, không mở Album) + nút "Mở Album" trong `JournalPanel` (thay dòng "Sắp có…").
4. `AlbumRail` + chuyển tab + nhớ focus.
5. `AlbumTab` + `EntryCard` (đã gặp / chưa gặp / mới / lỗi ảnh).
6. `StampCard` + tab Tem.
7. `DiaryPage` (rỗng, 1–2 trống, ≥3 trống, mép rách).
8. `SeasonPage` + tự mở một lần.
9. Trạng thái S1–S18 (§8) — chụp ảnh từng trạng thái vào `artifacts/album/`.
10. `tools/CaptureAlbum.gd` (đề xuất, **chưa tạo**) — mở Album ở 3 tab + nhật ký + tổng kết, chụp off-screen như `CaptureQuests.gd`, để lần review sau có ảnh thật.

Điều **không** được làm trong PR này: đổi `AlbumRules`/`AlbumActions` (ngoài phần Architect đã chốt), đổi schema save, thêm action mới, sửa `SceneRebuilder` ngoài 1 dòng `_ui_menu_active`, đổi `project.godot`, thêm asset font/ảnh (ảnh do @ProductSpec/art lo).

---

## 16. Chưa kiểm chứng

Nói thẳng để không ai đọc tài liệu này thành "đã chạy":

- **Chưa có ảnh render đối chiếu.** Panel đã có code thật (W1.12, `game/ui/AlbumPanel.gd`, dựng Control thuần code — không `.tscn` đúng §9.1) nhưng **chưa chụp ảnh render trong Godot**; wireframe ở trên vẫn là hình vẽ bằng chữ. Tôi sẽ kiểm ảnh render thật trước khi nói "giao diện đã đúng".
- **Số đo lấy từ đọc code, không từ chạy game.** 1120 × 648, 4 cột, 190 × 182 là tính từ `RpgMenuFrame` (margin 24/18, dải 66/70) + `RpgMenuTheme` + canvas 1280 × 720. Nếu `MenuFrame` vẽ khác thực tế khi chạy, các số này lệch — bước 2 phải chỉnh lại.
- **Tương phản** tính bằng công thức WCAG trên hex, chưa đo bằng máy.
- **`assets/ui/album/` chưa tồn tại** (`Test-Path` = false) và không có ảnh nào — trạng thái S5/S6 là thiết kế cho tình huống đó, không phải mô tả hiện trạng.
- **Chưa chốt lại Q1–Q7** — Q8 đã có câu trả lời theo code (8 tem mốc, §5.7); Q1–Q7 mọi chỗ phụ thuộc đều đã có fallback, nhưng fallback không phải quyết định cuối.
