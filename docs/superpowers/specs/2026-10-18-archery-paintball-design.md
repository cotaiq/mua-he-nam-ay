# Bắn cung mới + Trường súng sơn — thiết kế (2026-10-18)

Hai phần, làm lần lượt: **Phần 1 (bắn cung)** xong và người chơi thử rồi mới làm **Phần 2 (súng sơn)**. Phần chung (ngắm khi di chuyển) làm trong Phần 1 và Phần 2 dùng lại.

## Chung: ngắm và bắn khi đi / chạy / bay

- Giương cung (chuột phải) không còn khóa chân: WASD đi, Shift chạy, bay (`game.flying`) vẫn bay. Bắn được ở mọi lúc đó. Không giới hạn thời gian giữ ngắm, không run tay, không lắc tâm.
- **Thân trên đè lên thân dưới**: `game/UpperBodyOverlay.gd` (SkeletonModifier3D, chạy sau AnimationPlayer, trước `BowAimModifier`). Nó lấy mẫu clip vũ khí (Bow_Draw / Bow_Hold / Bow_Release, sau này Gun_*) tại thời điểm hiện tại cho các xương từ `Spine` trở lên (cột sống, cổ, đầu, vai, tay) và ghi đè pose lên khung xương; chân và hông giữ clip di chuyển (Idle / Walk / Player_Jog / Player_Sprint / bay). Trọng số = `aim_blend`.
- **Hướng thân**: đứng yên thì cả người quay theo hướng ngắm như bây giờ. Khi di chuyển, chân quay theo hướng đi, `BowAimModifier` xoay cột sống thêm phần chênh giữa hướng đi và hướng ngắm (chia đều cho Spine/Spine01/Spine02, tối đa ±100°). Chênh quá 110° (đi lùi khi ngắm): người quay mặt về hướng ngắm và clip Walk chạy lùi (tốc độ âm).
- Tốc độ khi ngắm: không đổi (đi, chạy, bay đều như lúc không ngắm).
- `Archery._can_bow()` bỏ điều kiện `game.flying`; `SceneRebuilder._archery_hold_still()` chỉ quay người khi đứng yên.
- Các vị trí phóng tên / camera qua vai tính theo vị trí thật của người (đang chạy, đang bay) mỗi frame.

## Phần 1: Bắn cung

### Cảm giác ngắm
- **Bù trọng lực**: hướng bắn được tính bằng `ArrowRules.aim_for(from, target, speed)` (đã có, test hook đang dùng) để mũi tên rơi đúng điểm tâm ngắm chỉ vào, trong tầm bắn của lực kéo hiện tại. Ngoài tầm: bắn góc 45° về phía đó và đường dự đoán cho thấy nó rơi ngắn.
- **Đường bay dự đoán**: khi dây căng > 0.3, một dải 24 chấm (MultiMesh, unshaded, mờ dần) mô phỏng `ArrowRules.step` tới chỗ chạm đầu tiên (raycast từng đoạn), một vòng nhỏ ở điểm rơi. Ở khu tập hiện cả dải; ngoài khu tập chỉ hiện 8 chấm đầu (đủ thấy hướng, vẫn phải tự canh xa).
- **Tâm ngắm** (CombatHUD): vòng co từ to xuống nhỏ theo `draw`, chấm giữa sáng lên khi đầy lực.
- **Phản hồi**: dấu báo trúng (X trắng, đỏ khi trúng hồng tâm), tiếng "phập" khi cắm bia / cây, "bụp" khi nổ bóng. Hồng tâm ở phát ≥ 20 m: `Engine.time_scale` 0.35 trong 0.3 s thật (không khi đang pause, giống `Finisher`), camera đuổi theo mũi tên 0.6 s rồi về.

### Tư thế
- Kiểm tra lại cách cầm: cung trong lòng tay trái (dùng `PlayerBones.palm`), dây và mũi tên gặp ở ngón tay phải, khuỷu tay phải ngang vai khi đầy lực. Sửa bằng `BowAimModifier` / `Archery.on_pose`.
- Nếu clip Bow_Draw (text-to-motion) vẫn xấu sau khi sửa: đề xuất làm lại bằng Meshy (10–20 credit), **hỏi người chơi trước khi tiêu**.

### Khu tập bắn cung "Bãi tập cung"
- Vị trí: bãi trống sau trường, giữa suối và dinh thự hoang, quanh (32, −115) (kiểm tra lại bằng quét đất: phẳng, không cây/nhà/đường/nước, không chạm đường mòn núi và đường đua ở x = 20). Tọa độ ghi trong `assets/places.json` (`bai_tap_cung`, các làn).
- Dựng (`game/life/activities/ArcheryRange.gd`): vạch đứng có mái tre lợp lá, 3 làn bia rơm tròn 5 vòng (10 / 20 / 30 m), lưới chắn sau bia, cờ gió, bảng kỷ lục gỗ (E). Có collider.
- **Tập tự do**: bắn không giới hạn; trong khu tập mũi tên cắm bia không mất (về ống khi rời bia/sau 3 s), không tốn `mui_ten`.
- **Thử thách** (E ở bảng, chọn một): 
  1. *Bia tĩnh*: 10 phát, cộng điểm vòng (10/8/6/4/2).
  2. *Bia lắc*: bia 20 m trượt ngang, 10 phát.
  3. *Bóng bay*: 8 bóng bay lơ lửng/trôi, 45 s, điểm = số bóng + thời gian thừa.
  4. *Gió*: bia 30 m, gió ngang thay đổi mỗi phát (cờ cho biết), mũi tên bị đẩy theo gió.
  Người chơi có thể di chuyển trong vùng vạch đứng (dài 6 m) khi thi.
- **Luật thuần** `game/core/ArcheryRules.gd`: điểm vòng theo khoảng cách tới tâm, tổng điểm, huy chương (ngưỡng trong `assets/data/archery.json`), kỷ lục tốt nhất. Có test.
- **Phần thưởng** qua service: action `archery_result {challenge}` — điểm do scene báo nhưng handler kẹp trong khoảng hợp lệ của thử thách, lưu kỷ lục `profile/records/archery/<id>`, trả xu/XP theo huy chương lần đầu đạt (đồng 10 / bạc 20 / vàng 40 xu), vàng cả 4 → unlock `cung_sung` (Cung sừng: kéo 0.6 s, tốc độ +20 %, item mới trong bag). Nhiệm vụ ngày `th_cung` ở `challenges.json` (giver: bảng kỷ lục).

## Phần 2: Trường súng sơn

### Sân "Sân súng sơn"
- Vị trí: đồng cỏ bắc–đông dinh thự, quanh (70, −122), khoảng 40 × 30 m (quét đất như trên). `assets/places.json` (`san_sung_son`), bố cục trong `assets/data/paintball_arena.json`: 2 trại (đỏ / xanh), ~20 vật nấp (thùng phuy, lốp chồng, tường ván, ụ hơi kiểu paintball thật), ụ đồi giữa (vòng giữ đồi), chỗ đặt cờ, các điểm nấp (vị trí + hướng an toàn) cho AI.
- `game/life/activities/paintball/PaintballArena.gd`: dựng lưới rào cao, vật nấp có collider, khu chờ người bị loại, chú trọng tài áo vàng ở cổng (E: chọn chế độ, độ khó).

### Trang bị
- Marker paintball thật: thân súng, phễu đạn trên, bình CO2 sau (mesh thủ tục `PaintballMeshes.gd`), mặt nạ + áo giáp cho mọi người trong trận (đội đỏ / xanh).
- Đạn: bay 60 m/s, rơi theo trọng lực, tầm hữu ích ~35 m, tản nhỏ khi chạy. 100 viên mỗi người, nạp ở trại (R).
- Trúng: vỡ sơn → decal màu của đội bắn lên người và vật nấp (pool 64 decal, mờ sau 60 s).

### Luật (thuần, `game/core/PaintballRules.gd`, có test)
- Trúng 1 phát = loại: giơ tay, đi ra khu chờ (đúng luật thật). Trận 3 phút.
- **Loại trực tiếp**: đội còn người thắng; hết giờ thì đội còn nhiều người hơn thắng.
- **Cướp cờ**: một cờ giữa sân; mang về trại đối phương là thắng; người cầm cờ bị loại thì cờ rơi tại chỗ.
- **Giữ đồi**: đứng trong vòng giữa (không có đối thủ trong vòng) tích 1 điểm/s, 60 điểm thắng; chế độ này hồi sinh ở trại sau 5 s.

### Đội và AI
- Người chơi + Cu Tí, Cái Hoa, Thằng Tèo (đỏ) đấu 4 trẻ làng (xanh). Thân NPC từ `RealismCharacters` (kiểu Meshy trẻ con), clip UAL có sẵn: Pistol_Aim_Up/Neutral/Down, Pistol_Shoot, Pistol_Reload, Crouch_Idle/Fwd, Jog, Sprint, Hit_Chest.
- `PaintballBot.gd`: máy trạng thái chọn điểm nấp (an toàn với đối thủ đã thấy, gần mục tiêu của chế độ), chạy tới, ngồi nấp, nhô ra ngắm (thời gian phản ứng + độ lệch theo độ khó), bắn loạt ngắn, đổi chỗ khi bị bắn sát, xông lên khi đội đông hơn; mang cờ / giữ vòng theo chế độ. Tầm nhìn bằng raycast tới vật nấp.
- Người chơi cầm súng: dùng chung camera qua vai và `UpperBodyOverlay`; cần clip Meshy cầm súng (thư viện: rifle idle/aim/shoot/reload, ~3 credit mỗi clip, ~12–15 credit) — **hỏi trước khi tiêu**.
- HUD: thời gian, số người còn mỗi đội / điểm đồi / ai cầm cờ, đạn còn.
- Phần thưởng qua service: `paintball_result {mode, won, hits}` (handler kẹp số liệu), xu/XP khi thắng, kỷ lục, nhiệm vụ ngày `th_sung_son` ("thắng 1 trận").

## Kiểm tra
- Unit test: `ArcheryRules`, `PaintballRules`, action handlers, `UpperBodyOverlay` (xương chân giữ clip di chuyển, xương tay theo clip vũ khí).
- Thăm dò headless: bắn trúng bia khi đang chạy / đang bay; bot chơi hết một trận mỗi chế độ ra kết quả.
- Mỗi phần chụp một lượt ảnh cuối (cửa sổ ngoài màn hình, chỉ khi game của người chơi đang tắt).
