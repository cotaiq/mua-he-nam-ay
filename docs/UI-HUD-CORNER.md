# UI-HUD-CORNER — Thiết kế lại cụm HUD góc dưới-phải (R1)

| | |
|---|---|
| **Dự án** | Mùa Hè Năm Ấy — `D:\game`, thiết kế trên clone `D:\Dev\game-ui-hud` nhánh `ui-hud-corner`, baseline `main` @ `f1ac46f` |
| **Tác giả** | @UI-Designer — 15/11/2026 |
| **Phản hồi nguồn** | Sếp (15/11 16:51, R1): "quá to và sắp xếp không thông minh, dư khoảng trống trong góc, nhưng lại tràn ra ngoài. chiếm sạch diện tích của game, che hết các màn hình game, giảm size của các buttons, xếp thông minh về hướng góc" |
| **Trạng thái** | **Thiết kế chốt số đo — docs-only, chưa code.** @SWE-Builder dựng theo §7; @PM gộp + chạy cổng |
| **Đơn vị** | Mọi số là **logical px trên canvas 1280×720** (stretch `canvas_items`); dp = logical × 0.5 theo quy ước touch của team |

---

## 0. TL;DR — baseline đo thật → thiết kế mới

Baseline chạy thật `tools/MeasureHudDiscs.gd` trên `main` @ `f1ac46f` (headless, Godot 4.7.2):

| Chỉ số | Hiện tại (đo thật) | Thiết kế mới (verify bằng script) | Δ |
|---|---|---|---|
| Cụm chiêu (bbox mặt đĩa) | **490.3 × 490.3** (739.7,179.7 → 1230,670) | **387 × 306** (843,364 → 1230,670) | **−50.7% diện tích** (240.394 → 118.422 px²) |
| Phủ màn hình | 38.3% ngang × **68.1%** cao | **30.2% ngang × 42.5% cao** | hết che nửa màn hình |
| Đĩa (mặt vẽ) | 90 px (45 dp) | **64 px (32 dp)**, orb **80 px (40 dp)** | −29% / −30% |
| Vùng chạm nhỏ nhất | 90 px (45 dp) | **88 px (44 dp)** — mọi đĩa | giữ nguyên ngưỡng AC |
| Số đĩa hiển thị | 15 (đủ chiêu) | **15** — không phân trang | không đổi |
| Khoảng cách mặt đĩa gần nhất | 7.4 px (fireflies/fan) | **18 px** (orb↔hàng A/B), trong hàng 26 px | thoáng hơn |
| Nhảy/E vs đĩa gần nhất | 6.4 px | **15 px** | không đè |
| Mép gesture (mặt đĩa) | 50 px (25 dp) | **50 px** — giữ đúng tư thế EDGE đã duyệt | không đổi |

Bố cục đổi từ **vòng cung 208° dọn ra giữa màn hình** thành **quạt tổ ong (hex) bám góc**: orb đánh thường ngồi ngay góc, 14 đĩa technique xếp thành 4 hàng tổ ong tỏa lên-trái, cặp Nhảy/E chuyển sang **hàng cột bên trái cụm** (xem §4 — đây là thay đổi bố cục duy nhất cần PM/Sếp awareness).

---

## 1. Vùng chạm: mặt vẽ nhỏ, vùng chạm ẩn 88 px (trả lời câu hỏi 1 của PM)

**Chọn phương án "vùng chạm ẩn lớn hơn hình vẽ"** — không phải đĩa 88 px hiện hình:

| Thành phần | Mặt vẽ (face) | Vùng chạm (tap) | dp mặt / dp chạm |
|---|---|---|---|
| Orb đánh thường | **80 px** | **88 px** | 40 dp / 44 dp |
| 14 đĩa kỹ năng | **64 px** | **88 px** | 32 dp / 44 dp |
| Nhảy / E (giữ nguyên) | 88 px | = mặt | 44 dp |

**Lý do bằng số:** 15 vòng chạm 88 px không chồng nhau chiếm tối thiểu ≈ 15 × 88² × 0.87 ≈ **100.000 px²** — nếu mặt vẽ cũng 88 px thì cụm không thể nhỏ hơn 490×490 hiện tại (đã kiểm chứng: lattice 88 phải rộng ≥ 430 px). Tách mặt vẽ khỏi vùng chạm là **đòn bẩy duy nhất** vừa giảm thị giác vừa giữ ngưỡng 44 dp. Vùng chạm ngoài mặt vẽ là **kính trong suốt** — không vẽ gì, chỉ bắt `_has_point`.

**Cách kiểm (không cần tool mới):** `tools/MeasureHudDiscs.gd` **đã in riêng** `face r` và `tap r` từng đĩa và đã có 2 rule sẵn dùng đúng cho phương án này:
- `MIN_TARGET := 88.0` áp cho **tap** (`hit_radius()`) — giữ nguyên, tiếp tục pass;
- check `tap circles overlap` (`min_hit_gap < 0`) và `faces overlap` (`min_gap < 0`) — giữ nguyên.

Đề nghị siết thêm 2 dòng cho CI (không bắt buộc): `nearest faces ≥ 12 px`, `nearest tap circles ≥ 2 px` — thiết kế này đo được 18 px và 2 px.

**Cài đặt:** `HotbarSlot.hit_radius()` hiện = `disc_r × HIT_F` (HIT_F = 1.0). Đổi thành **một công thức duy nhất: `hit_radius() = max(disc_r, 44.0)`** — đĩa 64: 44; orb: 44. Control rect của slot đặt = 88×88 (hiện `setup(side = d.z * 2.0)` → cho `side = 88`), mặt vẽ `set_disc(32/40)`. `_has_point` + `_draw` dùng sẵn `disc_r`/`hit_radius` nên không phải vẽ lại logic.

---

## 2. Bố cục cụm — quạt tổ ong bám góc (trả lời câu hỏi 2)

Thay 2 vòng cung 208° quanh orb giữa màn hình bằng **lattice tổ ong gốc ở orb**, hàng song song mép đáy, tỏa lên-trái — góc màn hình được lấp bằng chính orb, hết "khoảng trống trong góc", hết tràn lên giữa màn hình.

**Công thức (const cho SWE):**

```
ORB_C   = (1190, 630)      # tâm orb; mặt 80 → cách mép phải/đáy đúng 50 px
FACE    = 64               # đĩa; ORB_FACE = 80
TAP     = 88               # vùng chạm mọi đĩa (r 44)
STEP_X  = 90               # bước ngang trong hàng  (2 px hơi thở giữa 2 vùng chạm)
STEP_Y  = 78               # bước hàng (hex: √(45² + 78²) = 90.05 → 2.05 px hơi thở)
EDGE    = 50               # mặt đĩa cách mép phải/đáy — đúng EDGE đang duyệt
# hàng chẵn (A, C): x = 1190 − i·90      | hàng lẻ (B, D): x = 1190 − 45 − i·90
# y hàng A..D = 630, 552, 474, 396 (= 630 − k·78)
```

**Bảng 15 vị trí (tâm, logical px):**

| Hàng | y | Đĩa (x) |
|---|---|---|
| A (đáy) | 630 | kame **1100** · heal **1010** · water **920** |
| B | 552 | dash **1145** · kick **1055** · meditate **965** · fan **875** |
| C | 474 | parry **1190** · shield **1100** · quake **1010** · fireflies **920** |
| D (đỉnh) | 396 | star_leap **1145** · dinh_than **1055** · whirlwind **965** |
| Orb | 630 | **1190** |

Khoảng cách then chốt (đã verify script, §6): orb↔A1 = orb↔B1 = **90** (mặt cách 18 px); trong hàng **90** (mặt cách 26 px, tap cách 2 px); hàng↔hàng chéo **90.05**; mọi cặp khác ≥ 150.

**Cặp Nhảy/E — chuyển vị trí (quyết định bố cục duy nhất, xem lý do ở §4):**

| Nút | Rect mới (logical px) | Mép phải | Mép đáy |
|---|---|---|---|
| Nhảy (trên) | **740..828 × 432..520** | 452 px | **200 px** |
| E (dưới, hiện theo ngữ cảnh) | **740..828 × 536..624** | 452 px | **96 px** |

Cặp thành cột đứng sát **cạnh trái cụm** (cách đĩa gần nhất — fan — 15 px), giữ nguyên kích thước 88×88, khoảng Nhảy↔E = 104 (khe 16 px), giữ đủ hai rule mép ≥ 96 px của AC-03B.4. Prompt "Nhấn E…" (feed giữa-đáy) giờ nằm **sát trái nút E** — cùng cụm ngang, dễ liên kết; feed phải thu lại: `GameHUD._build_centre_feed` đổi `offset_right = 140` → **88** (feed kết thúc x = 728, cách cặp nút 12 px).

**Cảnh báo va chạm được xử lý:** joystick (trái) cách cặp 518 px; vùng toast/prompt kết thúc trước cặp nút; không đĩa nào đè la bàn nhiệm vụ (`QuestHud` ở y 295..333, cụm mới chỉ tới y 364).

---

## 3. Diện tích chiếm — con số mục tiêu (trả lời câu hỏi 3)

- **Hiện tại (đo thật):** 490.3 × 490.3 = 240.394 px² = 26% canvas (38.3% × 68.1% màn hình).
- **Mục tiêu:** bbox mặt đĩa **387 × 306 = 118.422 px² → −50.7%** (đạt cả mục tiêu "GIẢM so với 490×490" lẫn yêu cầu "giảm size buttons" của Sếp).
- Tầm với từ góc: cụm chỉ vươn **437 px sang trái** và **356 px lên trên** (hiện tại 540/540) — vùng nhìn giữa màn hình được trả về cho gameplay.
- Phủ màn hình: **30.2% ngang × 42.5% cao** (1920×1080: 580×459 physical px — hết cảnh "che hết các màn hình game").

---

## 4. Vì sao cặp Nhảy/E phải rời góc (transparent decision)

Với cặp nút giữ nguyên ở miệng cung (1096..1184 × 432..624), **mọi** bố cục bám góc đều gục**: ô góc 96-px là "túi" chặn toàn bộ hàng sát mép (đĩa chỉ được tới 50 px mép — lệch rule 96 px của cặp nút tới 3 hàng lattice), orb không thể xuống góc, và cụm lại phải dọn ra giữa màn như hiện tại — đúng nguyên nhân R1. Đã thử 3 phương án thay thế (corner-centric arcs, orb-centric span ngắn, honeycomb chừa hốc cặp nút): tất cả đều bbox ≥ 460 hoặc orb cách góc ≥ 200 px.

**Chốt:** orb nhận vị trí prime (ngón cái phải nghỉ sẵn ở đó), Nhảy/E chuyển sang cột cạnh trái cụm — vẫn trong nửa phải, vẫn 88 px, vẫn đủ rule mép 96 px, cách orb 415–445 px (ngang với khoảng attack→jump của các ARPG mobile). E vốn chỉ hiện khi có ngữ cảnh nên không chiếm chỗ thường trực.

> Nếu Sếp muốn Nhảy/E nằm khác (vd. cạnh mép phải phía trên cụm), công thức §2 cho phép dịch cột cặp nút tự do theo trục X — mọi ràng buộc (mép ≥ 96, không đè đĩa, không chạm feed) vẫn kiểm được bằng cùng script.

---

## 5. Quy tắc thích ứng — một công thức cho mọi màn (trả lời câu hỏi 5)

Canvas logic **1280×720** + stretch `canvas_items` (giữ nguyên `project.godot`): mọi độ phân giải dùng **cùng một hệ toạ độ**, chỉ nhân scale vật lý `s = min(W_screen/1280, H_screen/720)`. Không có media query, không có layout riêng cho từng máy:

| Thành phần | Công thức | 1920×1080 (s=1.5) | 1280×720 (s=1.0) | Điện thoại 20:9 (vd. 2340×1080) |
|---|---|---|---|---|
| Mặt đĩa / orb | 64·s / 80·s | 96 / 120 px | 64 / 80 px | 96 px (32 dp) / 120 px (40 dp) |
| Vùng chạm | 88·s | 132 px | 88 px | 132 px (**44 dp**) |
| Nhảy/E | 88·s vuông, mép đáy 96·s | 132 px, đáy 144 px | 88 px, đáy 96 px | 132 px (44 dp) |
| Bbox cụm | (387×306)·s | 580×459 px (30.2%×42.5%) | 387×306 px | 580×459 px = **193×153 dp** |
| Mép phải/đáy mặt đĩa | 50·s | 75 px | 50 px | 75 px (25 dp) |

Ghi chú 20:9: s = 1.5 → canvas 1920×1080 pillarbox, hai bên thừa 210 px vật lý mỗi bên — notch/tai và gesture bar đã tự thoả; mặt đĩa cách mép canvas 50 px (25 dp) và cặp nút 96 px (48 dp) đúng như AC-03B.4 đang duyệt.

---

## 6. Sơ đồ ASCII + bảng rect 3 độ phân giải (trả lời câu hỏi 6)

Canvas 1280×720, chỉ vẽ góc dưới-phải (mỗi ký tự ≈ 15.5×14.8 px):

```
x→          843   875  920  965  1010 1055 1100 1145 1190  1230 1280 (mép)
y 364 ─                                              ········╱D····
        396  D  ·   ·    ·   ○L   ○Y    ○J    ·    ·     ·
        ───────────────────────────────────────────────────
        432          ╔══╗ ← Nhảy (740..828 × 432..520)
        474  C  ·    ○M   ·   ○B    ○G   ○R    ·    ·     ·
        ───────────────────────────────────────────────────
        520          ╚══╝
        536          ╔══╗ ← E    (740..828 × 536..624)
        552  B  ○fan ·   ○H    ·    ○Z    ○D   ·    ·     ·
        ───────────────────────────────────────────────────
        624          ╚══╝
        630  A  ·    ○U   ·    ○P    ○K    ·    ·   (ORB) ·
        670 ─                                                       ┊ mép đáy
             (mặt đĩa 64 px = 4 ký tự; ○ = tâm đĩa; tap ẩn 88 px chưa tính trong ascii)
```

Bảng rect chốt (logical px; nhân `s` của §5 để ra physical):

| Rect | x0..x1 | y0..y1 |
|---|---|---|
| Bbox cụm (mặt đĩa) | 843..1230 | 364..670 |
| Orb (mặt) | 1150..1230 | 590..670 |
| Hàng A: kame / heal / water | 1068..1132 · 978..1042 · 888..952 | 598..662 |
| Hàng B: dash / kick / meditate / fan | 1113..1177 · 1023..1087 · 933..997 · 843..907 | 520..584 |
| Hàng C: parry / shield / quake / fireflies | 1158..1222 · 1068..1132 · 978..1042 · 888..952 | 442..506 |
| Hàng D: star_leap / dinh_than / whirlwind | 1113..1177 · 1023..1087 · 933..997 | 364..428 |
| Nhảy / E | 740..828 | 432..520 / 536..624 |
| Vùng chạm (tap circle) mọi đĩa | tâm ± 44 | tâm ± 44 |

**Verify script (đã chạy, PASS toàn bộ):** 15 đĩa; min tap target 88 px = 44 dp; cặp tap gần nhất 2.00 px, mặt gần nhất 18 px; Nhảy/E–đĩa gần nhất 15 px; không đĩa ra ngoài canvas; mặt ≥ 50 px mép phải/đáy; Nhảy/E ≥ 96 px mép; bbox 387×306 = −50.7% baseline. (Script: `python` — đính kèm trong lời bàn giao cho PM/SWE nếu cần chạy lại.)

---

## 7. Bàn giao @SWE-Builder — việc trong code (docs-only, tôi không đụng)

| # | Việc | File | Ghi chú |
|---|---|---|---|
| 1 | Đổi hằng: `ORB_R 57.4→40`, xoá `GAP/MID_DEG/RINGS`, thay bằng lattice §2 (`STEP_X 90`, `STEP_Y 78`, 4 hàng) | `game/CombatHUD.gd` | `_disc_of`/`orb_centre`/`_disc_box` viết lại theo bảng toạ độ §2 (có thể hard-code 15 toạ độ — đã verify) |
| 2 | `hit_radius() = max(disc_r, 44.0)`; control rect 88×88, mặt `set_disc(32/40)` | `game/HotbarSlot.gd` | HIT_F/ORB_EDGE_F bỏ hoặc giữ = 1.0 cho tương thích |
| 3 | Cặp Nhảy/E: action_cluster neo đáy-trái của cụm mới — rect §2 (740..828), giữ `ACTION_STEP 104`, size 88 | `GameHUD.gd` `_build_stick_and_actions` | đổi offset anchor từ góc phải sang toạ độ tuyệt đối theo canvas |
| 4 | Feed: `offset_right 140 → 88` | `GameHUD.gd:329` | feed kết thúc x 728, thoát cặp nút 12 px |
| 5 | Cập nhật comment + kỳ vọng MeasureHudDiscs nếu muốn siết (faces ≥ 12, taps ≥ 2) | `tools/MeasureHudDiscs.gd` | tool **không cần sửa rule** — chạy lại là pass với số mới (jump 452/200, interact 452/96) |
| 6 | Gán chiêu ↔ vị trí theo bảng §2 (gần orb = chiêu dùng hằng ngày; dinh_than/whirlwind ở hàng D, fan ở ô mép ngoài hàng B — cả ba vốn ẩn-đến-khi-học / khoá-vật-phẩm nên đặt xa) | `game/CombatHUD.gd` SLOTS | thứ tự gán có thể đổi cùng ProductSpec nếu có usage data — phải giữ rule "EXTRA_DISCS + fan ở các ô ngoài" |

Lưu ý khi chạy tool trên clone mới: nếu headless báo `ERROR: Resource file not found: res://assets/ui/cursor_48.png` — đó là cache import cũ (`.godot` copy từ `D:\game`), xoá `.godot/imported` rồi re-import; không liên quan HUD (tool vẫn in đo đủ, exit code có thể 1 vì error này).

**Nghiệm thu tối thiểu trước khi bàn trả PM:** `MeasureHudDiscs.gd` xanh với 0 failures (2 rule sẵn) + ảnh chụp thật `--touch-controls` ở 1280×720 và 1920×1080 theo checklist 8 điểm UI-UX §11.4 — tôi sẽ soi render thật và chốt lại tài liệu này sau khi SWE có code.
