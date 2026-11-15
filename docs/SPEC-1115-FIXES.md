# SPEC-1115-FIXES — Đặc tả & Acceptance Criteria: HUD vòng kỹ năng, chuột phải, sàn shop, NPC/động vật

- Nguồn yêu cầu: tin nhắn Sếp 15/11 16:51 + 3 ảnh + comment trong ảnh 1 (REQ-1115).
- Baseline: `main @ f1ac46f`, đo thật ngày 15/11 bằng `tools/MeasureHudDiscs.gd` (Godot 4.7.2 headless) và đọc code.
- Trạng thái: **draft để review** — chỗ `___` chờ UI-Designer chốt số cuối cho R1; root-cause R3/R4 chờ Architect (§4.4 chỉ nêu giả thuyết cần kiểm chứng, không kết luận).

---

## 1. PRD ngắn

**Vấn đề.** Bản build 15/11 có 4 nhóm lỗi người chơi nhìn thấy ngay: (R1) cụm 15 đĩa kỹ năng chiếm ~26% canvas, góc màn hình bỏ trống trong khi cụm lấn vào giữa màn hình; (R2) bấm chuột phải xoay camera lại vô tình kích hoạt Đỡ/đánh như phím Q/R; (R3) ở Tạp hóa Cô Lan nhân vật chìm dưới mặt sàn; (R4) NPC và con vật (chó, người ngoài đường) đứng chết một chỗ.

**Người dùng mục tiêu.** Người chơi bản desktop (chuột + bàn phím) và touch (Android); reviewer nhìn screenshot/video thì không bị UI che hết khung hình.

**Phạm vi.**
- In: layout HUD vòng kỹ năng, mapping input chuột, va chạm sàn các công trình nâng, hành vi NPC/động vật trong làng, kiểm thử tự động cho cả 4 nhóm.
- Out: nội dung kỹ năng mới, thiết kế HUD khác (thanh máu, hotbar, quest card giữ nguyên), enemy AI (sói/monster), hiệu năng thế giới.

**Tiêu chí thành công.** Cả 11 mục AC ở §3 đạt, `MeasureHudDiscs` PASS 0 failures với số mới, cổng test đầy đủ xanh, mắt nhìn không còn 4 hiện tượng trên.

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
| **R1.1** | Là người chơi, tôi muốn đĩa kỹ năng nhỏ hơn để không che màn hình. | Đường kính hiển thị đĩa thường ≤ **72 px** (từ 90); attack orb ≤ **88 px** (từ 112). Số chốt: ___ (UI-Designer). Tap circle khi bật touch vẫn ≥ **88 px = 44 dp**. | T (MeasureHudDiscs) + M | P1 |
| **R1.2** | ...tôi muốn cụm ôm sát góc dưới-phải, lấp khoảng trống góc. | Tâm attack orb cách góc dưới-phải canvas ≤ **180 px mỗi trục** (từ 280 px; số chốt ___). Bbox cụm không vượt mép canvas; jump/interact vẫn cách mép 96 px và không bị orb đè (EDGE MEASURE giữ 0 failures). | T + M | P1 |
| **R1.3** | ...tôi muốn tổng diện tích che phủ giảm mạnh. | Bbox cụm tổng ≤ **120.000 px²** (giảm ≥ 50% so với 240.400 hiện tại; số chốt ___). Không kỹ năng nào bị ẩn/paging. | T | P1 |
| **R1.4** | ...và không mất chức năng khi thu nhỏ. | Đủ 15 đĩa; không 2 face giao nhau; mọi cặp (đĩa–đĩa, đĩa–nút, đĩa–panel) cách nhau ≥ **8 px** (hiện cặp gần nhất 7.4 px và heal–quest panel ~2.5 px là 2 vi phạm phải hết); tap circle ≥ 88 px khi touch; không vào vùng joystick; camera kéo qua cụm vẫn xoay. | T (DISC + EDGE MEASURE 0 failures) + M | P1 |
| **R2** | Là người chơi, tôi muốn chuột phải chỉ xoay camera, không đánh/đỡ. | Bấm/giữ/kéo **chuột phải** tại 3 vùng — thế giới, trên đĩa HUD, trên panel (menu/nhiệm vụ/đối thoại) — **không** kích hoạt attack hay parry (0 lần trigger trong 50 lần bấm mỗi vùng, test headless); camera vẫn xoay đủ trục; cầm cung giữ chuột phải vẫn **kéo cung** được, thả chuột phải không bắn; chuột trái bấm vào UI không làm nhân vật đánh. | H (test input mới) + M | **P0** |
| **R3** | Là người chơi, tôi muốn không chìm dưới sàn ở công trình nào. | Tại **mọi sàn nâng trong 5 công trình** (§4.3), đứng/bõ/nhảy xuống sàn: độ lệch chân so với mặt sàn hiển thị \|ΔY\| ≤ **2 cm (0.02 m)** ở ≥ 95% điểm đo, và không có điểm nào lệch > 4 cm; không rơi xuyên sàn. | H (tool scan mới + AuditCollision) + M (mắt tại Tạp hóa Cô Lan) | **P0** |
| **R3.5** | Là dev, tôi muốn sàn nâng có collider vật lý thật — physics tự nâng đỡ, không đo độ cao bằng hằng số hard-code. | Mọi sàn nâng (shop, nhà, trường, dinh, cầu, bậc thềm) là **`StaticBody3D` + `CollisionShape3D`** thật; **cấm** xác định độ cao đứng của nhân vật bằng hằng số/hàm hard-code trong code game (hiện trạng vi phạm: `SceneRebuilder.gd:1410-1411` `_floor_height` trả 0.16 trong hộp toạ độ, `:1427-1428` trả 0.41 cứng cho 1 rect). `_ground_height()` (SceneRebuilder.gd:1420) **chỉ còn dùng cho spawn/camera/địa hình thủ tục**, không quyết định vị trí đứng của nhân vật/NPC. | H (raycast ≥ 5 điểm/sàn assert có collider; nhân vật đứng 2 giây không tụt > 2 cm) + T (script grep cấm thêm hằng số toạ độ sàn mới vào SceneRebuilder) | **P0** |
| **R4.1** | Là dev, tôi cần biết chính xác vì sao NPC/động vật đứng yên. | Báo cáo root-cause có **file:line** cho từng phân hệ (NPC có trong NpcLife không? nav_blocked bao nhiêu edge? con chó/l NPC ngoài đường là node ai di chuyển? AnimLod/LOD có tắt animation không?). Điều kiện chặn bắt đầu R4.2-R4.4. | M (đọc code + log `NPC nav: ... blocked`) — việc của Architect | **P0** (điều tra) |
| **R4.2** | Là người chơi, tôi muốn NPC sống động, đi lại thật. | Mỗi NPC ngoài trời, trong cửa sổ quan sát **60 giây** (tốc độ game thật, thời gian ban ngày): đổi vị trí ít nhất 1 lần và tổng quãng đường > 2× chiều dài thân; trải ≥ **3 trạng thái** (idle / di chuyển / hành vi seg hiện tại như làm vườn, đứng nói chuyện); animation Walk/Jog khớp tốc độ di chuyển (foot-slide: sai lệch tốc độ clip vs tốc độ thực ≤ 10%); không xuyên tường/prop; đúng lịch NpcSchedule của ngày đó. | H (headless capture 60 s + check nav_blocked = 0) + M | P1 |
| **R4.3** | ...tôi muốn con vật có vòng đời thật. | Mỗi con vật (chó, trâu, chim, cá, dế…): trong 60 giây ≥ 1 lần đổi vị trí > 1× chiều dài thân, ≥ **3 trạng thái** (nghỉ / đi lang thang / phản ứng — ví dụ chó chạy tới/né khi người chơi lại gần trong 3 m), clip chọn đúng theo tốc độ thực (RealismAnimals đã có cơ chế — node gốc phải di chuyển), không trượt băng, không xuyên vật thể. | H + M | P1 |
| **R4.4** | ...và không còn hard-code toạ độ trong code game. | 0 literal toạ độ `Vector3(số, số, số)` dùng làm vị trí đặt/wander/waypoint NPC-động vật trong `game/**.gd` (kể cả `LOOP_PLACES`, NpcLife.gd:118-120); mọi vị trí tra từ VillageNav place keys hoặc file cấu hình dữ liệu (scene.json/JSON) sửa được không cần build lại. Kiểm tự động bằng script scan (mở rộng ParseCheck) trong cổng. | H (script scan) | P1 |

---

## 4. Chi tiết & cách kiểm từng nhóm

### 4.1 R1 — HUD vòng kỹ năng
- Số hiện tại lấy từ `HudRadialLayout.gd` (SIDE 280, BUTTON 88 = 44 dp, ATTACK 112, ATTACK_CENTER (218,210), RINGS 5+9 wedge) và `GameHUD.gd` (canvas 1280×720, GAP 96, ACTION_STEP 104, CombatHUD.EDGE nâng ring 38 px).
- **Ngưỡng tối thiểu đã ghi ở bảng §3.** Khi UI-Designer chốt số cuối (đường kính đĩa, tâm orb, bbox), điền vào `___` và cập nhật `MIN_TARGET`/PASS rules của `tools/MeasureHudDiscs.gd` cho khớp — không hạ các quy tắc: tap ≥ 88 px (44 dp), không chồng, nằm trong canvas, 0 failures.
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

Cách kiểm R3.5:
- **H:** với mỗi sàn trong danh sách 5 công trình (+ thềm nhà, landing cầu thang), raycast thẳng đứng xuống tại ≥ 5 điểm → assert có `StaticBody3D` chặn; spawn nhân vật đứng 2 giây → assert tụt ≤ 2 cm.
- **T (script grep vào cổng CI):** cấm commit thêm hằng số toạ độ sàn mới vào `SceneRebuilder.gd` (mở rộng pattern scan của R4.4/ParseCheck: các hàm `_floor_height`/`_ground_height` không nhận rect/mức cao mới).

### 4.4 R4 — NPC/động vật sống động
- Giả thuyết cần Architect kiểm chứng (không kết luận sớm): (a) một số "người ngoài đường" là prop tĩnh chưa đăng ký NpcLife; (b) `nav_blocked > 0` sau khi ground cover bake chặn đường; (c) con chó là node gốc không được code nào di chuyển (RealismAnimals chỉ swap visual — node gốc đứng yên thì model đứng yên); (d) AnimLod tắt animation ở xa quan sát.
- Kiểm H: headless chạy 60 s thật (như pattern `tools/CheckNpcBikes.gd`/`PerfNpc.gd`), ghi vị trí mỗi giây → kiểm quãng đường, số trạng thái, sai lệch tốc độ clip vs tốc độ thực, va chạm xuyên (raycast biên).
- R4.4: script scan literal toạ độ trong cổng CI; mọi vị trí mới phải là place key (VillageNav/scene data).

---

## 5. Edge cases & rủi ro

**R1:** co giãn cửa sổ (WindowFit, canvas_items stretch); touch mode vs mouse mode; đĩa nhỏ làm tăng nhầm bấm khi touch (bù bằng tap circle 88 px); heal đĩa chạm panel nhiệm vụ (hiện ~2.5 px); hiển thị trên màn 4:3/21:9.

**R2:** giữ RMB kéo qua HUD rồi thả trên panel (dragging đã có xử lý SceneRebuilder.gd:4043-4047 — giữ nguyên); RMB khi cầm súng sơn (`AIMED`, sung_son) hiện chỉ chặn parry một phần (PlayerSkills.gd:225) — phải chốt lại; bắn cung cần vừa xoay camera vừa giữ draw; RMB trong cutscene/đối thoại; touch được mô phỏng thành mouse event (device emulation) không được đổi hành vi touch.

**R3:** nhảy/rơi từ trên cao xuyên slab (tunneling); đứng ở mép sàn/bậc cầu thang; NPC clerk cũng phải đứng đúng trên sàn quầy; save/load rồi quay lại shop; va chạm quầy đẩy player ra khỏi sàn.

**R4:** đêm NPC indoors hợp lệ (không đếm là đứng yên); FPS thấp AnimLod tắt clip ở xa → cửa sổ quan sát phải trong tầm LOD on; seed ngày khác cho lịch khác (không break xác định của save); nhiều NPC (perf); con vật rơi vào nước/mái nhà khi wander; nav_blocked sau ground cover bake giữa lượt chơi.

**Giả định cần kiểm chứng:** ngưỡng 8 px khoảng cách tối thiểu và 180 px tâm orb là đề xuất của ProductSpec (chưa có chuẩn thiết kế); tỉ lệ điểm sàn đạt ≥ 95% là mức đạt thực dụng — chờ Architect đo phân bố lỗi thật rồi mới chốt; các số liệu baseline lấy từ tool đo 15/11, không bịa.

---

## 6. Definition of Done (cả 4 nhóm)

- [ ] Cả 11 dòng bảng §3 đạt AC (gồm R3.5 kiến trúc), không ngoại lệ.
- [ ] `MeasureHudDiscs` + EDGE MEASURE: **0 failures** với số mới đã điền (không hạ ngưỡng 44 dp).
- [ ] Test headless R2, tool FLOOR MEASURE R3 (+ raycast/stand-test và script grep cấm hằng số sàn của R3.5), capture 60 s R4 vào cổng: full gate xanh (min_tests hiện 1191 + test mới), CI xanh.
- [ ] Mắt: 4 hiện tượng gốc không còn trên build thật (HUD nhỏ gọn góc phải; chuột phải chỉ xoay; không chìm sàn ở shop cô Lan; NPC/động vật đi lại).
- [ ] Review Architect pass, QA đối kháng pass, không regression (joystick, jump/interact, cung, combat Q/R giữ nguyên).

## 7. Thứ tự triển khai 2 sóng

- **Sóng 1 (R1 + R2, kèm R3 nếu kịp):** UI-Designer chốt số R1 → SWE sửa layout + mapping chuột → MeasureHudDiscs + test input mới xanh.
- **Sóng 2 (R3 + R4):** điều tra root-cause (R4.1 + gốc rễ R3) xong trước khi code → fix sàn + NPC → tool scan + capture 60 s xanh.
- R4.1 (điều tra) chạy song song với sóng 1 vì chỉ đọc code, không chặn ai.

## 8. Bàn giao

- @Architect: root-cause R3 + R4.1 kèm file:line, đề xuất hướng sửa cho R2 mapping; review AC số ở §3.
- @UI-Designer: chốt số `___` của R1 (đường kính đĩa, tâm orb tới góc, bbox), cập nhật UI-UX doc tương ứng.
- File này: `D:\Dev\game-spec-1115\docs\SPEC-1115-FIXES.md`, nhánh `spec/1115-fixes` (clone riêng của `D:\game @ f1ac46f`, không push origin).
