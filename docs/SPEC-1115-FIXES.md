# SPEC-1115-FIXES — Đặc tả & Acceptance Criteria: HUD vòng kỹ năng, chuột phải, sàn shop, NPC/động vật

- Nguồn yêu cầu: tin nhắn Sếp 15/11 16:51 + 3 ảnh + comment trong ảnh 1 (REQ-1115).
- Baseline: `main @ f1ac46f`, đo thật ngày 15/11 bằng `tools/MeasureHudDiscs.gd` (Godot 4.7.2 headless) và đọc code.
- Trạng thái: **số đã chốt, chờ triển khai** — các chỗ trống của R1 đã điền bằng `docs/UI-HUD-CORNER.md` v1 (`D:\Dev\game-ui-hud` @ `3588570`, verify script PASS, PM duyệt 15/11); root-cause R3/R4 đã có trong `FINDINGS-1115.md` (`D:\Dev\game-fix-1115`, @Architect 15/11) — §4.3/§4.4 cập nhật theo, thêm AC mới **R4.5 (AnimalBrain)** và **R4.6 (dữ liệu hoá)**.

---

## 1. PRD ngắn

**Vấn đề.** Bản build 15/11 có 4 nhóm lỗi người chơi nhìn thấy ngay: (R1) cụm 15 đĩa kỹ năng chiếm ~26% canvas, góc màn hình bỏ trống trong khi cụm lấn vào giữa màn hình; (R2) bấm chuột phải xoay camera lại vô tình kích hoạt Đỡ/đánh như phím Q/R; (R3) ở Tạp hóa Cô Lan nhân vật chìm dưới mặt sàn; (R4) NPC và con vật (chó, người ngoài đường) đứng chết một chỗ.

**Người dùng mục tiêu.** Người chơi bản desktop (chuột + bàn phím) và touch (Android); reviewer nhìn screenshot/video thì không bị UI che hết khung hình.

**Phạm vi.**
- In: layout HUD vòng kỹ năng, mapping input chuột, va chạm sàn các công trình nâng, hành vi NPC/động vật trong làng, kiểm thử tự động cho cả 4 nhóm.
- Out: nội dung kỹ năng mới, thiết kế HUD khác (thanh máu, hotbar, quest card giữ nguyên), enemy AI (sói/monster), hiệu năng thế giới.

**Tiêu chí thành công.** Cả 13 mục AC ở §3 đạt (thêm R4.5, R4.6), `MeasureHudDiscs` PASS 0 failures với số mới, cổng test đầy đủ xanh, mắt nhìn không còn 4 hiện tượng trên.

---

## 2. Baseline đo ngày 15/11 (f1ac46f, MeasureHudDiscs + đọc code)

| Chỉ số | Giá trị hiện tại | Nguồn |
|---|---|---|
| Số đĩa kỹ năng | 15 (14 wedge + attack orb) | `DISC MEASURE: 15 discs` |
| Đường kính đĩa thường | 90 px hiển thị, tap circle 90 px = 45 dp | đo 15/11 |
| Attack orb | 112 px đường kính (face r 57.4) | đo 15/11 |
| Cặp đĩa gần nhau nhất | fireflies/fan cách **7.4 px** | đo 15/11 |
| Bbox cụm | **490.3 × 490.3 px** (739.7,179.7 → 1230,670) trên canvas 1280×720 ≈ 26% | đo 15/11 |
| Tâm attack orb | (999.5, 439.5) — cách góc dưới-phải **280 px mỗi trục** | đo 15/11 |
| Cặp nút/đĩa gần nhất | jump/shield 6.4 px; heal đĩa ~2.5 px tới panel nhiệm vụ (rủi ro đã theo dõi) | EDGE MEASURE + team log |
| Mapping chuột | `act_attack` = Q + **chuột trái**; `act_parry` = R + **chuột phải**; `bow_draw` = chuột phải; `bow_shoot` = chuột trái | `project.godot:78,109,182,187` |
| Trigger đánh/đỡ | attack khi `act_attack` pressed (PlayerSkills.gd:190-191), parry khi `act_parry` pressed (PlayerSkills.gd:225) | đọc code |
| Camera | LMB và RMB đều set `dragging` để xoay camera (SceneRebuilder.gd:4019-4020) | đọc code |
| Sàn chợ | slab nâng `FLOOR_LIFT 0.14` (MarketMeshes.gd:28,199); nhà dân plinth `FLOOR_Y 0.35`, tầng 2 `UPPER_Y 3.45` (HouseBuilder.gd:33,41) | đọc code |
| Độ cao đứng hiện trạng | **hard-code bằng hàm**: `_floor_height` trả 0.16 trong hộp (-44..4, -101..-55) (SceneRebuilder.gd:1410-1411), `_ground_height` trả 0.41 cứng cho 1 rect (:1427-1428), `_manor_ground` mirror Manor.gd — không phải physics nâng đỡ | đọc code |
| NPC | có lịch seeded đầy đủ (NpcSchedule.gd) + nav đường làng (VillageNav), nhưng `nav_blocked` có thể > 0; động vật: module chỉ swap visual, chuyển động tuỳ code di chuyển node gốc (RealismAnimals.gd:3-6) | đọc code |

---

## 3. Bảng yêu cầu & AC

Cách kiểm viết tắt: **H** = test headless tự động (chạy godot `--headless`, vào cổng CI), **T** = tool đo (`MeasureHudDiscs`, `AuditCollision`, tool mới), **M** = mắt trên build thật.

| ID | Mô tả (User Story) | Acceptance Criteria — đo được | Cách kiểm | Ưu tiên |
|---|---|---|---|---|
| **R1.1** | Là người chơi, tôi muốn đĩa kỹ năng nhỏ hơn để không che màn hình. | Đường kính hiển thị đĩa thường ≤ **72 px** (từ 90); attack orb ≤ **88 px** (từ 112). Số chốt: **đĩa 64 px (32 dp), orb 80 px (40 dp)** — UI-HUD-CORNER v1 (`D:\Dev\game-ui-hud` @ `3588570`, verify script PASS, PM duyệt 15/11). Tap circle khi bật touch vẫn ≥ **88 px = 44 dp** ở **mọi đĩa** (vùng chạm trong suốt lớn hơn mặt vẽ — `hit_radius() = max(disc_r, 44.0)`). | T (MeasureHudDiscs) + M | P1 |
| **R1.2** | ...tôi muốn cụm ôm sát góc dưới-phải, lấp khoảng trống góc. | Tâm attack orb cách góc dưới-phải canvas ≤ **180 px mỗi trục** (từ 280 px; số chốt **tâm orb (1190, 630) = 90 px mỗi trục** — mặt 80, mép 50 px đúng EDGE). Bbox cụm không vượt mép canvas; bố cục đổi từ 2 vòng cung thành **quạt tổ ong bám góc** (bbox mặt đĩa 843..1230 × 364..670). Cặp Nhảy/E chuyển sang **cột bên trái cụm**: Nhảy 740..828 × 432..520, E 740..828 × 536..624 (PM duyệt — lý do: giữ cặp ở miệng cung thì **mọi** bố cục bám góc đều đổ, và 16 vùng chạm 44 dp + 2 nút an toàn 96 px không còn chỗ nào khác trong bbox, xem UI-HUD-CORNER §4); vẫn 88 px, E cách mép đáy 96 px; không bị orb đè (EDGE MEASURE giữ 0 failures; kỳ vọng tool sau dựng: jump 452/200, interact 452/96). | T + M | P1 |
| **R1.3** | ...tôi muốn tổng diện tích che phủ giảm mạnh. | Bbox cụm tổng ≤ **120.000 px²** (giảm ≥ 50% so với 240.400 hiện tại; số chốt **387 × 306 = 118.422 px² = −50,7%** — phủ 30,2% ngang × 42,5% cao, từ 38,3% × 68,1%). Không kỹ năng nào bị ẩn/paging — vẫn đủ 15 đĩa trên 4 hàng tổ ong. | T | P1 |
| **R1.4** | ...và không mất chức năng khi thu nhỏ. | Đủ 15 đĩa; không 2 face giao nhau; mọi cặp mặt (đĩa–đĩa, đĩa–nút, đĩa–panel) cách nhau ≥ **8 px** — số chốt: **min face gap 18 px** (orb↔hàng A/B), trong hàng 26 px, Nhảy/E–đĩa gần nhất (fan) 15 px; **tap circle không chồng: min tap gap ≥ 2 px** (thiết kế đạt 2,00 px, verify script PASS). Hai vi phạm cũ phải hết: fireflies/fan 7,4 px và heal–quest panel ~2,5 px; tap circle ≥ 88 px khi touch; không vào vùng joystick; camera kéo qua cụm vẫn xoay. | T (DISC + EDGE MEASURE 0 failures) + M | P1 |
| **R2** | Là người chơi, tôi muốn chuột phải chỉ xoay camera, không đánh/đỡ. | Bấm/giữ/kéo **chuột phải** tại 3 vùng — thế giới, trên đĩa HUD, trên panel (menu/nhiệm vụ/đối thoại) — **không** kích hoạt attack hay parry (0 lần trigger trong 50 lần bấm mỗi vùng, test headless); camera vẫn xoay đủ trục; cầm cung giữ chuột phải vẫn **kéo cung** được, thả chuột phải không bắn; chuột trái bấm vào UI không làm nhân vật đánh. | H (test input mới) + M | **P0** |
| **R3** | Là người chơi, tôi muốn không chìm dưới sàn ở công trình nào. | Tại **mọi sàn nâng trong 5 công trình** (§4.3), đứng/bõ/nhảy xuống sàn: độ lệch chân so với mặt sàn hiển thị \|ΔY\| ≤ **2 cm (0.02 m)** ở ≥ 95% điểm đo, và không có điểm nào lệch > 4 cm; không rơi xuyên sàn. | H (tool scan mới + AuditCollision) + M (mắt tại Tạp hóa Cô Lan) | **P0** |
| **R3.5** | Là dev, tôi muốn sàn nâng có collider vật lý thật — physics tự nâng đỡ, không đo độ cao bằng hằng số hard-code. | Mọi sàn nâng (shop, nhà, trường, dinh, cầu, bậc thềm) là **`StaticBody3D` + `CollisionShape3D`** thật; **cấm** xác định độ cao đứng của nhân vật bằng hằng số/hàm hard-code trong code game (hiện trạng vi phạm: `SceneRebuilder.gd:1410-1411` `_floor_height` trả 0.16 trong hộp toạ độ, `:1427-1428` trả 0.41 cứng cho 1 rect). `_ground_height()` (SceneRebuilder.gd:1420) **chỉ còn dùng cho spawn/camera/địa hình thủ tục**, không quyết định vị trí đứng của nhân vật/NPC. | H (`tools/verify/CheckFloors.gd`: raycast **≥ 4 điểm mỗi box** do baker sinh — assert hit ≈ mặt sàn **± 0.05**; stand test 2 s **\|Δy\| ≤ 0.02 m**; trước Pha 1 hai shop phải FAIL, sau Pha 1 PASS) + T (script grep cấm thêm hằng số toạ độ sàn mới vào SceneRebuilder) | **P0** |
| **R4.1** | Là dev, tôi cần biết chính xác vì sao NPC/động vật đứng yên. | Báo cáo root-cause có **file:line** cho từng phân hệ. **✅ Đã có 15/11 (`FINDINGS-1115.md` mục C):** người trong ảnh là NPC có lịch thật (NpcSchedule seed theo (id, ngày) + A* VillageNav) — đứng yên **đúng thiết kế** ở 4 trường hợp (errand 'market' đứng ngắm hàng 45–80 phút, engage quay mặt khi người chơi trong 3 m, nói chuyện theo cặp, clerk giữ quầy); **chó là hard-code thật** — spawn cứng (1.4, 0, 8.0) + wander bằng sin (`SceneRebuilder.gd:3222-3224`, `:3371-3378`), không va chạm, không nhận biết; trâu/chim/cá/dã thú cùng loại (`:3379-3476`). R4.2–R4.6 mở khoá. | M (đọc code + log `NPC nav: ... blocked`) — việc của Architect | **P0** (điều tra) |
| **R4.2** | Là người chơi, tôi muốn NPC sống động, đi lại thật. | Mỗi NPC ngoài trời, trong cửa sổ quan sát **60 giây** (tốc độ game thật, thời gian ban ngày): đổi vị trí ít nhất 1 lần và tổng quãng đường > 2× chiều dài thân; trải ≥ **3 trạng thái** (idle / di chuyển / hành vi seg hiện tại như làm vườn, đứng nói chuyện); animation Walk/Jog khớp tốc độ di chuyển (foot-slide: sai lệch tốc độ clip vs tốc độ thực ≤ 10%); không xuyên tường/prop; đúng lịch NpcSchedule của ngày đó. Capture chuỗi frame mỗi 5 s trong **3 giờ game**: **≥ 70% villager ngoài trời đổi vị trí** (FINDINGS mục C). | H (headless capture 60 s + check nav_blocked = 0; capture 3 giờ theo mẫu `tools/CaptureViews.gd`) + M | P1 |
| **R4.3** | ...tôi muốn con vật có vòng đời thật. | Mỗi con vật (chó, trâu, chim, cá, dế…): trong 60 giây ≥ 1 lần đổi vị trí > 1× chiều dài thân, ≥ **3 trạng thái** (nghỉ / đi lang thang / phản ứng — ví dụ chó chạy tới/né khi người chơi lại gần trong 3 m), clip chọn đúng theo tốc độ thực (RealismAnimals đã có cơ chế — node gốc phải di chuyển), không trượt băng, không xuyên vật thể. Triển khai bằng **AnimalBrain (R4.5)** — bắt đầu từ chó (case Sếp thấy rõ nhất), rồi trâu/dã thú, xoá block sin `3371-3476`. | H + M | P1 |
| **R4.4** | ...và không còn hard-code toạ độ trong code game. | 0 literal toạ độ `Vector3(số, số, số)` dùng làm vị trí đặt/wander/waypoint NPC-động vật trong `game/**.gd` (kể cả `LOOP_PLACES`, NpcLife.gd:118-120); mọi vị trí tra từ VillageNav place keys hoặc file cấu hình dữ liệu (`village_life.json`/JSON) sửa được không cần build lại. Kiểm tự động bằng script scan (mở rộng ParseCheck) trong cổng. | H (script scan) | P1 |
| **R4.5** | Là người chơi, tôi muốn con vật có "não" thật — AnimalBrain thay đường sin hard-code. | `game/life/animals/AnimalBrain.gd` (file mới): state machine sleep/rest/wander/graze/flee/lead + need timers; wander = điểm ngẫu nhiên quanh "nhà", đi trên `VillageNav` khi gần đường; né vật cản bằng ray mask như NpcLife; cao độ qua `_animal_ground` sẵn có; visual vẫn nhờ RealismAnimals (chọn clip theo tốc độ thật — không viết lại). **Golden case chó (seed cố định, 60 s sim headless): thăm ≥ 3 vùng** khác nhau quanh nhà; **rời điểm gốc ≥ 10 m**; **không xuyên tường/prop** (ray biên); **phản ứng người chơi ≥ 1 lần khi vào < 6 m** (chạy lại/vẫy đuôi/sủa — SFX `dog_bark` sẵn có, bỏ chạy khi bị đánh); giữ chế độ dắt dây của hoạt động "Chọc chó" (`SceneRebuilder.gd:2103-2108`). | H (60 s sim seed cố định) + M | P1 |
| **R4.6** | Là mod, tôi muốn chỉnh hành vi làng không cần build lại — dữ liệu hoá. | Toàn bộ bảng toạ độ FINDINGS mục C (HOMES, EXTRAS, CYCLISTS, LOOP_PLACES, ROADS, SHOP_*, dog spawn, đường sin bị xoá) chuyển vào **`assets/village_life.json`** + loader `game/life/npc/LifeConfig.gd`; personality từng con vật (seed, bán kính nhà, mức thuần) cũng trong file. **Golden test headless: nạp JSON == giá trị bảng cũ** (bit-exact); **0 toạ độ hard-code mới** trong `game/**.gd` (trùng cổng R4.4); **seed `Schedule.rand(id, day, salt)` giữ nguyên** — cùng input ra cùng output, save không lệch (deterministic). | H (golden test + script scan) | P1 |

---

## 4. Chi tiết & cách kiểm từng nhóm

### 4.1 R1 — HUD vòng kỹ năng
- Số hiện tại lấy từ `HudRadialLayout.gd` (SIDE 280, BUTTON 88 = 44 dp, ATTACK 112, ATTACK_CENTER (218,210), RINGS 5+9 wedge) và `GameHUD.gd` (canvas 1280×720, GAP 96, ACTION_STEP 104, CombatHUD.EDGE nâng ring 38 px).
- **Số cuối đã chốt (UI-HUD-CORNER v1 @ `3588570`, PM duyệt 15/11 — bảng §3 đã điền):** đĩa 64 px / orb 80 px / tap 88 px = 44 dp; tâm orb (1190, 630); bbox mặt đĩa 387 × 306 = 118.422 px² (−50,7%); min face gap 18 px, min tap gap 2 px; cặp Nhảy/E cột 740..828 × 432..520 và 536..624. Bố cục mới: quạt tổ ong 4 hàng bám góc (công thức `STEP_X 90`, `STEP_Y 78`, EDGE 50) thay 2 vòng cung — bảng 15 vị trí từng đĩa ở UI-HUD-CORNER §2, bàn giao cho SWE ở §7 của tài liệu đó. `tools/MeasureHudDiscs.gd` **không cần sửa rule** (MIN_TARGET 88 áp cho tap, check overlap giữ nguyên) — chạy lại là pass với số mới; có thể siết thêm 2 dòng CI: nearest faces ≥ 12 px, nearest tap circles ≥ 2 px.
- Kiểm M: chụp `tools/CaptureHud.gd` + nhìn build thật ở 2 tỉ lệ cửa sổ (1280×720 và full-screen 16:9) + bật/tắt touch mode.

### 4.2 R2 — Chuột phải
Chuỗi nhân quả đã xác minh (đọc code 15/11): chuột phải ∈ `act_parry` (`project.godot:112`) → `_parry()` (PlayerSkills.gd:225), nên giữ chuột phải để xoay camera vô tình ra đòn; chuột trái ∈ `act_attack` (`project.godot:81`) → combo khi bấm world. Camera cũng bắt drag bằng cả 2 nút (SceneRebuilder.gd:4019).

Hướng sửa (chốt cuối do SWE-Builder theo đề xuất Architect): tách mouse khỏi `act_attack`/`act_parry` (giữ Q/R), giữ `bow_draw`=RMB/`bow_shoot`=LMB; camera drag giữ nguyên cả 2 nút.

```mermaid
flowchart TD
    A[InputEventMouseButton] --> B{button_index?}
    B -- trái -- > C{GUI dùng sự kiện?}
    C -- có: panel/menu/đĩa -- > Z1[Không đánh - camera không xoay]
    C -- không: thế giới -- > D{cầm cung?}
    D -- có -- > E[bow_shoot: bắn tên]
    D -- không -- > F[Không tự đánh - chỉ bắt drag camera nếu giữ kéo]
    B -- phải -- > G{cầm cung?}
    G -- có -- > H[bow_draw: kéo cung + camera xoay]
    G -- không -- > I[Chỉ xoay camera - KHÔNG parry/attack]
```

Test headless mới (mở rộng `test_movement_input.gd`/`TestAllSkills.gd`): mô phỏng `InputEventMouseButton` trái/phải ở 3 vùng, đếm trigger `_combo()/_parry()/bow state`; assert camera `cam_yaw/cam_pitch` đổi khi kéo; assert cung vào trạng thái draw khi giữ RMB.

### 4.3 R3 — Sàn công trình (danh sách 5 công trình cần kiểm)
1. **Chợ**: sảnh chợ slab nâng `FLOOR_LIFT 0.14` (MarketMeshes.gd:28,199,204) + quầy **Tạp hóa Cô Lan** (`Shops.gd` id `tap_hoa`, index 2) + các quầy lân cận trong hall.
2. **Nhà dân 2 tầng**: plinth `FLOOR_Y 0.35`, tầng 2 `UPPER_Y 3.45`, cầu thang ngoài 18 bậc (HouseBuilder.gd:33,41,67).
3. **Trường học**: sân + phòng lớp.
4. **Dinh thự** (Manor.gd/ManorBreach.gd).
5. **Cầu** (Bridges.gd).

Cách kiểm H: tool mới (mở rộng `tools/AuditCollision.gd`/`tools/ScanSpawns.gd`) — với mỗi công trình, rải lưới điểm đứng trên mọi mặt sàn nâng, raycast từ chân xuống, so mặt sàn visual mesh; in bảng `FLOOR MEASURE:` kiểu `DISC MEASURE` (PASS/FAIL từng điểm + tỉ lệ đạt ≥ 95%, max ≤ 4 cm). Điểm hiện tượng gốc (chân chìm trong shop cô Lan) phải chuyển từ FAIL → PASS sau fix. Root-cause chính xác (thiếu collision box? terrain height sai chỗ? player bị đẩy qua slab?) do Architect bàn giao file:line trước khi sửa.

**R3.5 — AC kiến trúc (Sếp chỉ đạo 15/11):** "physics nó tự làm chứ? tính ngu thế này hèn gì để lọt bugs, fix hoài không xong?" — độ cao đứng hiện được tính bằng hàm (`_floor_height` hard 0.16 cho vùng chợ, `_ground_height` hard 0.41 cho 1 rect, `_manor_ground` mirror `Manor.gd`), nên mỗi sàn mới/công trình mới lại phải nhớ thêm số — đúng nguồn bug tái phát. Chuẩn kiến trúc mới:
- Sàn nâng = collider vật lý thật (`StaticBody3D` + `CollisionShape3D`), nhân vật đứng bằng physics engine, không qua bảng tra/hàm.
- `_ground_height()` bị giới hạn công dụng: chỉ dùng cho **spawn điểm ban đầu / camera / địa hình thủ tục (núi, hang, chân cầu)** — không được dùng để giữ nhân vật/NPC trên sàn.
- Di chuyển hiện trạng: các rect hard-code trong `_floor_height`/`_ground_height` (SceneRebuilder.gd:1410-1411, 1427-1428) chuyển thành collider tương ứng; kèm refactor nhỏ để không còn dead code.

Cách kiểm R3.5 (chi tiết theo FINDINGS-1115.md mục B — collider sinh từ dữ liệu mesh, không một toạ độ viết tay):
- **Kiến trúc:** Pha 1 — tool headless `tools/BakeFloorColliders.gd` (chạy 1 lần, output `assets/floor_colliders.json` cùng định dạng `prop_colliders.json`): quét mọi mesh tĩnh bằng đúng nguồn GroundCover, chọn mặt walkable (normal.y ≥ 0.3), nhóm mặt đồng phẳng → box có đáy = mặt sàn − 0.05; runtime loader `PropColliders.gd`. Người chơi đã thuần physics (`PlayerController.gd` `move_and_slide` + `is_on_floor`) — không sửa gì ở player. Pha 2–3: đổi neo GroundCover + ray NPC, co `_ground_height` còn terrain analytic (spawn/camera/LOD); **giữa các pha hàm GIỮ NGUYÊN** — thứ tự cưỡng bách, xem 6 rủi ro ở FINDINGS mục B §5.
- **H:** `tools/verify/CheckFloors.gd` — danh sách sàn **do chính baker sinh** (không hard-code): mỗi box lấy **≥ 4 điểm mẫu**, raycast từ +2 m xuống → assert hit ≈ mặt sàn **± 0.05** (baker sinh box với sai số ±0.05). **Trước Pha 1: 2 shop phải FAIL (ray xuyên tới terrain); sau Pha 1: PASS** — cổng đóng cửa trước/sau. Stand test: teleport người chơi lên từng sàn trong danh sách baker → đứng 2 s → assert `is_on_floor()` và **|Δy| ≤ 0.02 m**; bước vào/ra từng shop 20 lượt không tụt; NPC đi ngang sàn 10 lượt (FootIK trong dung sai).
- **T (script grep vào cổng CI):** cấm commit thêm hằng số toạ độ sàn mới vào `SceneRebuilder.gd` (mở rộng pattern scan của R4.4/ParseCheck: các hàm `_floor_height`/`_ground_height` không nhận rect/mức cao mới).

### 4.4 R4 — NPC/động vật sống động (root-cause đã chốt: FINDINGS-1115.md mục C)
- **Root-cause (Architect 15/11, file:line đầy đủ):** người trong ảnh là NPC có lịch thật (NpcSchedule seed theo (id, ngày), A* VillageNav) — đứng yên **đúng thiết kế** ở 4 trường hợp: errand "market" đứng ngắm hàng 45–80 phút (`NpcSchedule.gd:103-120`), engage quay mặt khi người chơi trong 3 m (`NpcLife.gd:726-745`), nói chuyện theo cặp, clerk giữ quầy. **Chó là hard-code thật:** spawn cứng (1.4, 0, 8.0), wander bằng sin (`SceneRebuilder.gd:3371-3378`) — quỹ đạo cắt ngang đường, gần trái sin vận tốc ≈ 0 nên trông như "đứng chết"; không va chạm, không nhận biết; trâu/chim/cá/dã thú cùng loại (`:3379-3476`).
- **Mô hình "gameplay thật" — 3 lớp (FINDINGS mục C):** (1) **AnimalBrain** cho động vật (`game/life/animals/AnimalBrain.gd`): state machine sleep/rest/wander/graze/flee/lead + need timers, wander quanh "nhà" + VillageNav, phản ứng người chơi (chó chạy lại trong 6 m, sủa `dog_bark`, bỏ chạy khi bị đánh) — AC R4.5; (2) **villager micro-life:** giữ schedule + A*, tại điểm đến thêm vi hoạt động (ngồi băng ghế, Idle_FoldArms, cụng ly), engage tự nhả sau N giây, chào khi đi ngang — đo bởi R4.2; (3) **dữ liệu hoá** `assets/village_life.json` + loader `LifeConfig.gd`, personality từng con vật trong file — AC R4.6. Giữ nguyên hàm seed `Schedule.rand(id, day, salt)` để save/test deterministic.
- **Thứ tự triển khai (mỗi bước 1 PR riêng):** (a) chó + AnimalBrain — case Sếp thấy rõ nhất; (b) trâu/dã thú chuyển AnimalBrain, xoá block sin `3371-3476`; (c) micro-life villager + engage auto-release; (d) move config ra JSON. Đã loại: NavMesh full-map + BehaviorTree cho cả làng — nặng cho mobile; waypoint A* + micro-life đạt ~90% hiệu ứng "sống" với chi phí thấp hơn.
- Kiểm H: golden test `village_life.json` == bảng cũ (R4.6); AnimalBrain 60 s sim seed cố định (R4.5 — ≥ 3 vùng, ≥ 10 m, không xuyên tường, phản ứng < 6 m); headless 60 s thật cho NPC (ghi vị trí mỗi giây → quãng đường, trạng thái, foot-slide, ray biên); capture chuỗi frame mỗi 5 s trong 3 giờ game → **≥ 70% villager đổi vị trí**, chó không lặp quỹ đạo sin; script scan toạ độ (R4.4/R4.6) vào cổng CI.

---

## 5. Edge cases & rủi ro

**R1:** co giãn cửa sổ (WindowFit, canvas_items stretch); touch mode vs mouse mode; đĩa nhỏ làm tăng nhầm bấm khi touch (bù bằng tap circle 88 px); heal đĩa chạm panel nhiệm vụ (hiện ~2.5 px); hiển thị trên màn 4:3/21:9.

**R2:** giữ RMB kéo qua HUD rồi thả trên panel (dragging đã có xử lý SceneRebuilder.gd:4043-4047 — giữ nguyên); RMB khi cầm súng sơn (`AIMED`, sung_son) hiện chỉ chặn parry một phần (PlayerSkills.gd:225) — phải chốt lại; bắn cung cần vừa xoay camera vừa giữ draw; RMB trong cutscene/đối thoại; touch được mô phỏng thành mouse event (device emulation) không được đổi hành vi touch.

**R3:** nhảy/rơi từ trên cao xuyên slab (tunneling); đứng ở mép sàn/bậc cầu thang; NPC clerk cũng phải đứng đúng trên sàn quầy; save/load rồi quay lại shop; va chạm quầy đẩy player ra khỏi sàn.

**R4:** đêm NPC indoors hợp lệ (không đếm là đứng yên); FPS thấp AnimLod tắt clip ở xa → cửa sổ quan sát phải trong tầm LOD on; seed ngày khác cho lịch khác (không break xác định của save); nhiều NPC (perf); con vật rơi vào nước/mái nhà khi wander; nav_blocked sau ground cover bake giữa lượt chơi.

**Giả định đã chốt / còn chờ:** ngưỡng mặt ≥ 8 px và tâm orb ≤ 180 px là đề xuất của ProductSpec — thiết kế chốt đã **chặt hơn** (min face gap 18 px, tâm orb 90 px, verify script PASS, PM duyệt); tỉ lệ điểm sàn đạt ≥ 95% của R3 giữ nguyên là mức đạt thực dụng, CheckFloors đo từng điểm ± 0.05; Δ cao sàn shop so với terrain là số liệu duy nhất còn thiếu — baker Pha 1 (`BakeFloorColliders.gd`) tự đo và in ra khi chạy, không chặn bắt tay; các số liệu baseline lấy từ tool đo 15/11, không bịa.

---

## 6. Definition of Done (cả 4 nhóm)

- [ ] Cả **13 dòng** bảng §3 đạt AC (R1.1–R1.4, R2, R3, R3.5, R4.1–R4.6), không ngoại lệ.
- [ ] `MeasureHudDiscs` + EDGE MEASURE: **0 failures** với số mới đã điền (không hạ ngưỡng 44 dp; kỳ vọng jump 452/200, interact 452/96).
- [ ] Test headless R2; tool FLOOR MEASURE R3 + CheckFloors R3.5 (≥ 4 điểm/box ± 0.05, stand 2 s |Δy| ≤ 0.02, grep cấm hằng số sàn); capture 60 s R4.2/R4.3 + AnimalBrain 60 s sim R4.5 + golden test `village_life.json` R4.6 vào cổng: full gate xanh (min_tests hiện **1.220** tại `f1ac46f` + test mới), CI xanh.
- [ ] Mắt: 4 hiện tượng gốc không còn trên build thật (HUD tổ ong gọn góc phải; chuột phải chỉ xoay; không chìm sàn ở shop cô Lan; NPC/động vật đi lại, chó phản ứng người chơi).
- [ ] Review Architect pass, QA đối kháng pass, không regression (joystick, jump/interact, cung, combat Q/R giữ nguyên; save không lệch sau khi dữ liệu hoá).

## 7. Thứ tự triển khai 2 sóng

- **Sóng 1 (R1 + R2, kèm R3 nếu kịp):** số R1 **đã chốt** (UI-HUD-CORNER v1) → @SWE-Builder dựng layout theo UI-HUD-CORNER §7 (bảng 15 vị trí + công thức lattice) + mapping chuột theo FINDINGS mục A (bỏ chuột phải khỏi `act_parry`, giữ `bow_draw` = RMB) → MeasureHudDiscs + test input mới xanh.
- **Sóng 2 (R3 + R4):** root-cause **đã có** (FINDINGS mục B/C) — R3 theo kế hoạch 4 pha của mục B (baker collider trước, hàm giữ nguyên giữa các pha); R4 theo thứ tự (a)→(d) mục C (chó AnimalBrain trước) → CheckFloors + FLOOR MEASURE + capture 60 s + golden test xanh.
- R4.1 (điều tra) đã xong 15/11 — không còn chặn.

## 8. Bàn giao

- @SWE-Builder: dựng R1 theo `docs/UI-HUD-CORNER.md` §7 (clone `D:\Dev\game-ui-hud` @ `3588570`); R2 theo FINDINGS mục A; R3 theo FINDINGS mục B pha 1→4; R4 theo FINDINGS mục C thứ tự (a)→(d).
- @Architect: root-cause R3/R4 đã giao (FINDINGS-1115.md); việc còn — review AC mới **R4.5/R4.6** ở §3 và bản cập nhật §4.3/§4.4.
- @UI-Designer: số R1 **đã chốt** trong UI-HUD-CORNER v1 (không còn chỗ trống); việc còn — soi render thật sau khi SWE có code (checklist 8 điểm UI-UX §11.4) và chốt lại tài liệu.
- File này: `D:\Dev\game-spec-1115\docs\SPEC-1115-FIXES.md`, nhánh `spec/1115-fixes` (clone riêng của `D:\game @ f1ac46f`, không push origin). Nguồn số liệu: `docs/UI-HUD-CORNER.md` (clone `D:\Dev\game-ui-hud` @ `3588570`) + `FINDINGS-1115.md` (`D:\Dev\game-fix-1115`).
