# Mùa Hè Năm Ấy — Thiết kế gameplay tổng thể

Ngày: 2026-09-29 · Trạng thái: đã duyệt từng phần trong phiên brainstorming, chờ duyệt bản viết.

## 1. Mục tiêu và trụ cột

Thu hút người chơi quay lại lâu dài bằng **khám phá, giải đố và những pha "ra chiêu" tinh nghịch, đẹp mắt**, trong không khí làng quê Việt Nam thập niên 90. Không máu me, không bạo lực thật.

Trụ cột:
1. **Khám phá có thưởng**: mọi ngóc ngách (hang, thác, núi, biển, thành phố) đều giấu thứ gì đó.
2. **Giải đố thay cho cày**: vật phẩm quý mở bằng trí óc (mini-game), không phải bằng số lần đánh.
3. **Chiêu thức mạnh, vui, không máu**: hiệu ứng rực rỡ, kết cục hài hước; không bao giờ làm hại dân làng.
4. **Sống cùng làng**: nhiệm vụ đến từ những nơi và những người có thật trong làng.
5. **Không bao giờ hết game**: các mùa nối tiếp, tiến trình dài hạn được giữ.

Không làm (bây giờ): chơi mạng, tài khoản, trao đổi giữa người chơi, bán vật phẩm tăng sức mạnh bằng tiền thật.

## 2. Kiến trúc (sẵn sàng mở rộng online)

```
Cảnh 3D / UI  ──request(action, params)──▶  GameService (interface)
                                              ├─ LocalService (bây giờ)
                                              └─ NetService  (sau này, cùng API)
                                                     │
                                            Rules thuần (game/core/*)
                                                     │ trả Events
                                            State thuần (JSON, có version)
```

- Mọi thay đổi có giá trị (xu, vật liệu, vật phẩm, trang bí kíp, tem mùa, nhiệm vụ, mở hòm, mở khóa phương tiện) **chỉ** xảy ra qua `GameService.request()`. Cảnh và UI không tự sửa State.
- `request()` là **bất đồng bộ ngay từ đầu**: `var r = await service.request(action, params)`, trả `{ok, events, error}`. `LocalService` trả trong cùng khung hình, `NetService` sau vài trăm ms. UI luôn có trạng thái "đang chờ" (khóa nút, xoay vòng) và xử lý `ok = false`. Nhờ vậy lên online không phải viết lại UI.
- **Rules** là script thuần (không truy cập scene), kiểm thử được headless, dùng lại được trên server. Server sau này là **Godot headless** chạy đúng các file Rules này. Các Rules hiện có (`JobRules`, `FarmRules`, `RaceRules`, `BikeRules`, `FishingRules`, `ArrowRules`) giữ kiểu này và được gọi qua GameService.
- **Nội dung là dữ liệu** trong `assets/data/`: `items.json`, `rarity.json`, `loot_tables.json`, `quests/*.json`, `chests.json`, `puzzles.json`, `seasons.json`, `hints.json`, `cave_rooms.json`. ID cố định, không đổi nghĩa khi đã phát hành. Chữ hiển thị (tên, mô tả, lời thoại) nằm trong dữ liệu để sau này dịch được.
- **Ngẫu nhiên có seed** (người chơi, mùa, ngày, đối tượng), nên kết quả tái lập được và server kiểm tra lại được. Client không tự quyết phần thưởng.
- **Mini-game** tách làm hai phần: phần chơi (client) và phần chấm (`PuzzleRules.verify(puzzle_id, seed, answer)`). Client chỉ gửi đáp án hoặc lời giải.
- **Lưu trữ**: `PlayerProfile` (lâu dài) và `SeasonProgress` (theo mùa), mỗi file có `version` và bộ nâng cấp từng bước. `SaveGame.gd` hiện có chuyển sang đọc và ghi qua lớp này.
- **Sự kiện** (Events) là dữ liệu: `{"type": "grant", "xu": 40}`, `{"type": "unlock", "id": "can_dau_van"}`… UI chỉ lắng nghe Events để hiện thông báo và hiệu ứng.

## 3. Thời gian và mùa

- **Đồng hồ theo giờ hệ thống** là mặc định (như hiện nay). Chế độ "Tự do" vẫn giữ cho ai chỉ chơi được giờ cố định; nó chỉ đổi giờ trong game (ánh sáng, hoạt động theo giờ).
- **Ngày mới, mùa và mọi trần thưởng luôn tính theo ngày thật** (`GameClock.real_day_index()` sẵn có), bất kể chế độ đồng hồ, nên đổi chế độ không cày lại được thưởng ngày.
- Không giới hạn thời gian chơi mỗi ngày. **Ngày mới** bắt đầu lúc 6:00 giờ thật, khi đó: bảng tin có 3 việc mới, Mẹ cho tiền tiêu vặt, một số hòm, thảo dược và vật liệu mọc lại. Bỏ lỡ một ngày không bị phạt.
- Giờ trong ngày có ý nghĩa: chợ buổi sáng, cá lười buổi trưa, đom đóm và ma buổi tối, chiếu phim bãi tối thứ Bảy.
- **Mùa**: dài 35 ngày thật, chung lịch cho mọi người chơi. Mùa được tính từ ngày hệ thống theo `seasons.json` (offline; chỉnh ngày máy thì chỉ tự lừa mình) hoặc do server phát (online). `GameClock` có thêm `season_id()` và `season_day()`. Hết danh sách mùa thì **quay vòng** từ đầu với seed mới; mùa mới chỉ thêm khi có nội dung.
- **Tách lịch và tiến độ**: lịch mùa chỉ quyết định *chủ đề, sự kiện, thời tiết, cửa hàng tem, nhiệm vụ và phần thưởng giới hạn thời gian*. **Cốt truyện, tầng hang, phương tiện và căn cứ mở theo tiến độ của từng người chơi**, luôn bắt đầu từ chương 1 và tầng 1, dù vào game ở mùa nào.
- **Mùa 1 "Mùa hè năm ấy"**: phát hành cùng nội dung cốt lõi (Hang Bí Mật tầng 1–3, căn cứ, truyền thuyết chương 1); sự kiện hè và hội làng cuối hè. Các mùa dự kiến tiếp theo: Mùa mưa bão, Trung thu, Tết, Mùa lúa chín, Mùa diều.
- **Lịch trong mùa**:
  - chợ phiên các ngày 5, 10, 15, 20, 25 (thương lái bán đồ hiếm);
  - một ngày bão theo seed (sự kiện trong nhà);
  - Rằm tháng Bảy ngày 15 (thả đèn);
  - thời tiết mỗi ngày (nắng, mưa, nồm) ảnh hưởng tới cá, bẫy hang và côn trùng;
  - **tuần lễ hội** ngày 29–35: thi đấu, chợ đêm, pháo hoa.
- **Hết mùa**: tổng kết mùa thành một trang album kèm danh hiệu.
  - Giữ lại: cấp độ, căn cứ, bộ sưu tập, vũ khí, bí kíp, phương tiện, quan hệ, trang phục.
  - Tem mùa chưa tiêu hết thì mất; đồ mua bằng tem thì giữ.
  - Nhiệm vụ mùa đã qua không còn; nội dung cốt lõi (chương, tầng hang) không bao giờ hết hạn.
- Người chơi mới vào giữa mùa chơi cốt lõi từ đầu, cộng sự kiện của mùa đang diễn ra; chỉ lỡ phần thưởng giới hạn của những ngày đã qua.

## 4. Kinh tế và phần thưởng

| Loại | Nguồn | Chỗ tiêu | Quy tắc |
|---|---|---|---|
| Xu | việc vặt, bán cá/rau/thảo dược, thưởng bắt kẻ gian, tiền tiêu vặt | đồ ăn, đạn, dụng cụ, phí chế, chợ phiên, trò hội | thu nhập lặp lại có trần mỗi ngày |
| Vật liệu | khám phá, hang, nhặt ven sông, phá bẫy | căn cứ, chế và nâng cấp vũ khí | không mua được bằng xu |
| Trang bí kíp | hòm (nhất là hòm quý), boss, câu đố truyền thuyết | học hoặc nâng chiêu lớn | — |
| Tem mùa | nhiệm vụ mùa, lễ hội, bảng tin | cửa hàng mùa (trang phục, trang trí, danh hiệu) | hết hạn cuối mùa |

- KN và cấp độ (tối đa 20) tăng máu, thể lực và nội lực, và cho điểm nâng chiêu cơ bản. Chiêu lớn phải có bí kíp.
- **Nhịp KN**: chơi thong thả khoảng 1 giờ mỗi ngày thì lên cấp 10 sau khoảng 2 tuần và cấp 20 sau khoảng 2 mùa. KN đến từ nhiệm vụ (chính), giải đố, khám phá lần đầu và vô hiệu hóa kẻ gian; bảng KN nằm trong dữ liệu và được một test mô phỏng kiểm tra.
- **Năm bậc độ hiếm**: Thường, Tốt, Hiếm, Quý, Huyền thoại (màu trắng, xanh lá, xanh dương, tím, vàng).
- **Bảo hiểm mở hòm**: sau 8 hòm liên tiếp không ra đồ Hiếm trở lên, hòm thứ 9 chắc chắn ra Hiếm trở lên. Bộ đếm lưu trong State.
- **Chống lạm phát**:
  - Giá bán theo độ hiếm (đồ sói hiện 150/250 xu được hạ về bảng giá mới).
  - Bán cùng một loại trong một ngày thì mỗi món sau được giá thấp hơn món trước 10%, tối thiểu còn 40% giá gốc.
  - Trần mỗi ngày: 3 việc bảng tin, 1 lần tiền tiêu vặt, 5 lần thưởng bắt kẻ gian.
- **Chỗ tiêu lớn**:
  - căn cứ 5 cấp: 200, 600, 1500, 3500, 8000 xu, cộng vật liệu theo cấp;
  - nâng vũ khí +1 tới +5;
  - chế đồ nghịch; trang phục; trang trí.
- **Nhịp**: chơi thong thả một giờ được khoảng 200–300 xu cộng vật liệu. Mục tiêu nhỏ mỗi 1–2 buổi, mục tiêu lớn mỗi 1–2 tuần.
- **Thưởng khám phá**: lần đầu tìm thấy một địa điểm, loài hay câu đố thì có thưởng. Hoàn thành một bộ sưu tập được thưởng lớn kèm tem album.
- **Danh tiếng làng** và tim quan hệ (hệ thống `Affinity` sẵn có) mở giảm giá, quà và câu chuyện.
- Không có vật phẩm tăng sức mạnh bằng tiền thật; nếu sau này kiếm tiền thì chỉ đồ trang trí.

## 5. Nhiệm vụ

- Bỏ danh sách "MỘT NGÀY Ở LÀNG" trên HUD. Thay bằng:
  - **Sổ tay** (phím J): nhiệm vụ đang làm, đã xong, bộ sưu tập, album;
  - một dòng theo dõi nhiệm vụ đang ghim;
  - la bàn chỉ hướng chung (không đánh dấu chính xác), trừ nhiệm vụ nhập môn, bưu điện và nơi giao nhiệm vụ đã biết: những thứ này có dấu chính xác.
- **Nơi nhận nhiệm vụ**:

| Nơi | Nhiệm vụ |
|---|---|
| Bảng tin đầu làng | việc vặt hằng ngày (3 tờ mỗi sáng; mẫu từ các việc hiện có: dắt trâu, tìm gà, đưa thư, hái xoài, mua đồ, câu cá) |
| Đồn công an | truy bắt kẻ gian, tìm đồ thất lạc, điều tra theo manh mối |
| Trạm kiểm lâm và bảo vệ môi trường | dọn rác sông, trồng cây, gỡ bẫy thú, ngăn lâm tặc, đếm chim |
| Trạm thú y | tìm thú lạc, chăm vật nuôi ốm, cứu chim non, lùa trâu |
| Bưu điện | giao thư khắp vùng (dạy dùng phương tiện) |
| Trường học | câu đố, bài tập hè, thi đố vui (dùng `LessonBank` sẵn có) |
| Nhà văn hóa | chuẩn bị lễ hội mùa, các cuộc thi |
| Mẹ | việc nhà, tiền tiêu vặt |
| Ẩn | nghe lỏm, thư nhặt được, phát hiện chỗ bí mật |

- **Loại bước**: `go_to`, `talk`, `collect`, `deliver`, `subdue` (vô hiệu hóa), `solve` (mini-game), `photo`, `win` (thi đấu), `wait_until` (giờ, ngày).
- Mỗi nhiệm vụ trong JSON gồm: `id`, `giver`, `requires` (cấp, nhiệm vụ trước, mùa, giờ), `steps`, `rewards`, `repeat` (`once`, `daily`, `season`).
- **Nhập môn** (lần đầu chơi):
  1. Mẹ bảo sang chào trưởng thôn.
  2. Trưởng thôn dẫn tới bảng tin.
  3. Nhận một việc, làm xong, quay lại báo.
  4. Ông giới thiệu đồn công an và trạm thú y.
  5. Ông dặn *"Có gì chưa biết cứ sang hỏi ông."*
- **Trưởng thôn, nhà thông thái**:
  - hỏi được: tìm nhiệm vụ, cách chơi, xe đạp ở đâu, gợi ý truyền thuyết, gợi ý hang;
  - ông chỉ gợi ý, không nói thẳng đáp án;
  - interface bất đồng bộ `await HintProvider.ask(topic: String, state: Dictionary) -> String` (ông "ngẫm nghĩ" trong lúc chờ); bây giờ là `ScriptedHints` (câu gợi ý trong `hints.json` theo chủ đề và tiến độ), sau này là `AgentHints` (AI agent đọc cùng State, luật: chỉ gợi ý, không lộ đáp án, không bịa nội dung không có trong game).
- **Xe đạp không bao giờ mất**:
  - bản đồ ghi vị trí đỗ gần nhất; trưởng thôn gợi ý chỗ xe;
  - xe bị bỏ quá 400 m hoặc rơi xuống nước thì sáng hôm sau có ở sân nhà;
  - trả 10 xu ở bãi giữ xe chợ để gọi xe về ngay.
- **Phương tiện và chiêu đặc biệt** (mở bằng chuỗi nhiệm vụ):

| Mở được | Chuỗi nhiệm vụ |
|---|---|
| Xe đạp địa hình | thắng giải đua đèo, được xưởng xe tặng |
| Diều lượn (thả từ đỉnh núi) | giúp ông thợ diều, hoàn thành chuỗi cắm cờ đỉnh |
| Thuyền thúng (sông, biển gần bờ) | chuỗi dọn sạch sông của trạm môi trường |
| Cân đẩu vân (bay, mây ngũ sắc; thay chiêu Bay hiện có) | chuỗi truyền thuyết "Truyền nhân Tề Thiên": 3 sợi lông khỉ vàng trong Hang Bí Mật, rồi câu đố ở miếu trên đỉnh |
| Dịch chuyển tức thời giữa các cổng đá cổ (tốn nội lực) | tìm và kích hoạt từng cổng (làng, thác, đỉnh núi, thành phố, biển); mỗi cổng một câu đố nhỏ |

## 6. Hang Bí Mật

- **Lối vào sau màn thác nước.** Hang Dơi và chuỗi 3 rương hiện có trở thành tầng nhập môn dẫn tới đó.
- **Bố cục**:
  - ráp từ các mẫu phòng (`cave_rooms.json`: câu đố, hành lang bẫy, kho báu, phòng bí mật, hồ ngầm); seed của người chơi quyết định cách xếp; hình khối phòng dựng bằng code theo mẫu (như `game/mountain/Cave.gd`) cộng đá quét 3D và vật liệu đá sẵn có. Đây là phần tốn công nhất, nên lát cắt đầu chỉ làm 6–8 phòng để đo công;
  - mỗi tầng có 1 trại nghỉ (hồi sinh, lưu, dịch chuyển về làng), 3–5 nhánh, lối tắt một chiều, tường giả (bắn công tắc bằng ná, soi đèn pin);
  - mùa 1 có 3 tầng; mỗi mùa sau thêm tầng hoặc nhánh.
- **Cạm bẫy** (dính bẫy thì mất thể lực, về điểm gần nhất, không mất đồ):
  - đá lăn (hất văng);
  - lưới rơi (bấm liên tục để thoát);
  - sàn sập (rơi xuống hồ ngầm tầng dưới);
  - mũi tên tre bịt bông (choáng, sao quay);
  - khí ngủ (mờ màn hình, đi chậm);
  - đàn dơi (che tầm nhìn, soi đèn để đuổi).
- **Hòm khóa bằng mini-game**: mỗi hòm = loại mini-game + tham số + seed; độ hiếm quyết định độ khó (kích thước, số bước, thời gian, manh mối giả). Giải sai: hòm khóa lại 60 giây và đổi đề.
- **Khung mini-game chung**: mỗi loại gồm `generate(params, seed) -> puzzle` và `verify(puzzle, answer) -> bool` trong Rules (thuần, test được), cộng một cảnh chơi `PuzzleScene` phát `submitted(answer)` và `cancelled`. `PuzzleHost` mở cảnh, khóa điều khiển nhân vật và gửi đáp án qua GameService. Thêm loại mới là thêm một cặp Rules + cảnh, không đụng phần khác.
- **Lối thoát cho người nhỏ tuổi**: trưởng thôn gợi ý cách giải từng loại; vật phẩm hiếm **Chìa vạn năng** mở ngay một hòm Thường hoặc Tốt (không dùng cho Hiếm trở lên).

| Mini-game | Độ hiếm hay gặp |
|---|---|
| Khóa số xoay (manh mối trong phòng) | Thường |
| Khóa ổ canh nhịp | Thường, Tốt |
| Chuông đá nhớ nhịp | Tốt |
| Nối ống dẫn nước | Tốt, Hiếm |
| Ghép tranh trượt 3×3 → 5×5 | Tốt → Quý |
| Mê cung bi lắc | Hiếm |
| Cân đĩa đá | Hiếm |
| Câu đố dân gian, ghép chữ | Hiếm |
| Gương dẫn tia sáng (phòng 3D) | Hiếm, Quý |
| Tháp Hà Nội | Quý |
| Ô ăn quan với hồn giữ kho | Quý |
| Đẩy tượng đá (Sokoban 3D) | Quý, Huyền thoại |
| Hòm Huyền thoại: chuỗi 3 mini-game có giới hạn giờ | Huyền thoại |

- **Vũ khí**:
  - Gậy Như Ý (dài ra, quét văng);
  - Quạt Ba Tiêu (thổi bay lên trời, rơi vào đống rơm);
  - Súng nước Thủy Long (rồng nước đẩy lùi, trượt ngã);
  - Ná Thần (đạn sáng nổ pháo giấy, choáng);
  - Trống đồng (sóng âm choáng diện rộng);
  - Túi pháo đất màu (khói màu);
  - Dây trói Thần (tự trói kẻ đang choáng).
- **Bí kíp**: Định thân pháp (đóng băng kẻ gian), Phân thân (bản sao đánh lạc hướng), Hỏa Long chưởng (nâng chưởng hiện có), Lăng ba vi bộ (lướt liên tiếp).
- **Vật phẩm khóa nội dung**: lông khỉ vàng (Cân đẩu vân), đá khắc (cổng dịch chuyển).
- **Trong hang có "bọn săn kho báu lậu"** tranh hòm; vô hiệu hóa chúng thì công an áp giải, người chơi được thưởng.

## 7. Chiến đấu tinh nghịch

- **Không bao giờ tấn công được dân làng, bạn bè, vật nuôi**: đòn và vũ khí bỏ qua họ; họ né hài hước ("Ơ kìa!"); súng nước với bạn bè mở trò đấu súng nước.
- **Kẻ gian** (móc túi, trộm gà, lâm tặc, săn kho báu lậu):
  1. thanh **Lì** giảm dần khi trúng đòn;
  2. hết Lì thì **choáng** 8 giây;
  3. **trói** (Dây trói Thần hoặc Định thân pháp);
  4. **công an** tới bằng xe Minsk, còng tay, áp giải; ở nơi xe không vào được (hang, đỉnh núi, rừng) thì công an đi bộ tới từ điểm gần nhất xe đỗ được; trong hang, kẻ bị trói được đưa về trại nghỉ gần nhất và công an nhận ở đó;
  5. người chơi nhận thưởng xu, Huy hiệu Dũng cảm, đồ bị trộm trả lại dân làng (tăng quan hệ);
  6. không trói kịp thì kẻ gian tỉnh lại và bỏ chạy.
- **Động vật**: chó dữ, chó hoang, sói thì bị dọa chạy mất hoặc được thuần bằng đồ ăn; ong vỡ tổ thì hun khói; rắn nước bị xua bằng gậy (trườn đi mất); cua biển là thứ bắt được (vào bộ sưu tập hoặc bán).
- **Hồn ma nhỏ (wisp)** là "hồn hiền" lạc đường: soi đèn dẫn về miếu thì hóa đom đóm và rơi **tinh hồn** (nguyên liệu chế đồ trang trí phát sáng).
- **Ma đêm**: lột mặt nạ ra là kẻ gian trùm chăn. **Oan hồn dinh thự** (boss): giải đố và soi đèn để giải thoát, nhận bí kíp.
- **Người chơi hết thể lực**: ngất hài hước, tỉnh dậy ở nhà, Mẹ dặn dò; không mất KN, chỉ rơi một ít xu (nhặt lại được).
- **Hiệu ứng**:
  - lốc xoáy, rồng nước, sóng âm, chưởng lửa, pháo giấy, khói màu;
  - chữ tượng thanh ("BỤP!", "VÈO!", "OÁI!");
  - rung màn hình, slow-motion ở đòn kết;
  - kẻ gian rơi xuống đống rơm hoặc ao bèo;
  - không máu.
- **Cây kỹ năng** hiện có (Võ gậy, Nội công, Thân pháp) giữ cho chiêu cơ bản; chiêu lớn cần bí kíp.
- Bỏ phạt `Affinity.HIT` (−8 khi đánh dân làng) vì không còn đánh được. Trò đấu súng nước với bạn bè để sau (không thuộc đợt đầu).

## 8. Tự sự, truyền thuyết và nhập vai

**Khung kể**
- **Mở đầu game**: màn đen, giọng người lớn kể lại: *"Mùa hè năm ấy, tôi mười tuổi. Làng tôi có cây gạo đầu làng, có dinh thự bỏ hoang trên đồi, và có những chuyện mà người lớn chỉ kể khi trời đã tối…"*; rồi Mẹ gọi dậy.
- **Người chơi**: tự đặt tên, chọn trai hoặc gái (màn tạo nhân vật khi bắt đầu game mới). Học lớp ba, sống với Mẹ và **Bà nội** (nhân vật mới trong nhà).
- **Bà nội là người giữ chuyện.** Mỗi truyền thuyết mở đầu bằng **chuyện bà kể trước giờ ngủ** (đèn dầu, giọng thì thầm, tranh minh họa kiểu tranh Đông Hồ hoặc bóng rối): phiên bản dân gian, ma mị.
- **Giọng kể người lớn** (chữ nghiêng) ở đầu và cuối mỗi chương và trong nhật ký; bài học được gói trong một câu hồi tưởng, không giảng giải.
- **Hội bạn 3 đứa** (đều là trẻ con) đi cùng trong truyền thuyết:
  - Cu Tí: mập, nhát ma nhưng tốt bụng, lo phần hài;
  - Cái Hoa: mê sách, gợi ý khi giải đố;
  - Thằng Tèo: liều, hay khoác lác, kéo cả bọn vào chuyện.
- **Truyện tuyến tính**: không có nhánh lựa chọn; bài học đến từ diễn biến.

**Nhịp năm bước của mỗi truyền thuyết**

| Bước | Nội dung |
|---|---|
| 1. Bà kể | phiên bản ma mị trước giờ ngủ; mở truyền thuyết trong Sổ tay |
| 2. Tò mò | lời đồn, bạn bè thách; đêm đến nơi đó có ánh đèn lạ, tiếng khóc, bóng trắng |
| 3. Điều tra | manh mối quanh làng (thư cũ, gia phả, bia đá, lời kể các cụ, đồ vật) và một câu đố hoặc mini-game |
| 4. Đối mặt | gặp "con ma": không đánh nhau, **lộ ra sự thật** (án oan, hy sinh, hiểu lầm) |
| 5. Hóa giải | sửa điều sai (minh oan bằng chứng cứ, trả lại, xin lỗi, sửa mộ, thắp hương, thả đèn); cảnh kết ngắn; giọng kể người lớn đúc kết; thưởng bí kíp, vật phẩm, trang album |

**Các truyền thuyết** (chương 1 gồm ba chuyện đầu; các chuyện sau cho những chương tiếp theo):

| Nơi | Lời đồn | Sự thật | Giá trị |
|---|---|---|---|
| Cây gạo đầu làng | đêm rằm có bóng áo trắng khóc dưới gốc | bà cụ cô đơn ra đợi người chồng đi kháng chiến không về; cây gạo ông trồng ngày cưới; bọn trẻ tìm lại lá thư cuối và tên ông ở nhà bia tưởng niệm | uống nước nhớ nguồn, thủy chung |
| Dinh thự hoang (boss Oan hồn hiện có) | oan hồn dinh thự hại người | người hầu năm xưa bị vu trộm ngọc và đuổi đi; kẻ trộm thật là cậu ấm; viên ngọc vẫn dưới đáy giếng dinh thự; đưa chứng cứ cho trưởng thôn minh oan, làng dựng lại mộ | công lý, thật thà |
| Thú dữ trên núi (Sói đầu đàn) | sói thành tinh xuống bắt gia súc | lâm tặc phá rừng đẩy đàn sói xuống núi, sói đầu đàn bảo vệ bầy con; bắt lâm tặc, trồng lại rừng thì sói về núi; sói đầu đàn thành "bạn" | con người và thiên nhiên |
| Cây đa trên núi | ma cây đa làm người đi rừng lạc | hồn ông lang già dắt người đi vòng tránh vực đá lở; gốc đa từng là nơi dân làng trú bom | biết ơn, bảo vệ rừng |
| Hang sau thác (sợi chỉ xuyên suốt) | Tề Thiên từng ghé làng, giấu bảo bối trong hang | mở dần qua các chương: người xưa dùng hang cất báu vật của làng qua chiến tranh và đặt câu đố để chỉ người tử tế mới mở được; để ngỏ ranh giới thực và mơ | trí tuệ, lòng tốt được đền đáp |

**Không khí "sợ mà thích"** (phù hợp trẻ em): sương đêm, đèn lồng lay lắt, tiếng thì thầm và gió, bóng in trên vách, nến chập chờn, nhạc trầm. Không máu me, không xác chết, không dọa giật mình dồn dập; nỗi sợ luôn được hóa giải bằng sự thật và lòng tốt. Chủ đề lịch sử kể nhẹ nhàng, tôn trọng, không chính trị hóa.

**Kênh kể chuyện**: cảnh bà kể (tranh và chữ), hội thoại (khung chữ kèm chân dung), giọng kể người lớn, kể bằng môi trường (thư, bia đá, đồ vật), cảnh cắt ngắn ở lúc lộ sự thật (máy quay di chuyển kèm chữ).

**Kỹ thuật**: truyện là dữ liệu `assets/data/stories/<id>.json` (các bước gắn với nhiệm vụ, hội thoại với người nói, câu và điều kiện, cảnh bà kể, cảnh cắt); `StoryRules` quản tiến độ tuyến tính qua GameService; `Dialogue` và `Cutscene` là hai hệ thống hiển thị dùng chung cho cả nhiệm vụ lẫn truyện. Giọng đọc AI và ngôn ngữ khác để sau (chữ đã nằm trong dữ liệu).

## 9. Căn cứ, lễ hội, album (tóm tắt, sẽ có spec riêng)

- **Căn cứ bí mật**:
  - chòi trên cây gần sân bóng, 5 cấp (giá ở mục 4);
  - mỗi cấp mở thêm xưởng chế, tủ trưng bày bộ sưu tập, giường nghỉ, bản đồ kho báu;
  - bạn bè ghé chơi.
- **Lễ hội cuối mùa**: thi đấu (đua thuyền hoặc xe đạp, bóng đá, thả diều, bắn ná), chợ đêm, pháo hoa; điểm thi đổi tem mùa và danh hiệu.
- **Album**: nhật ký tự động mỗi ngày (điểm nhấn), bộ sưu tập (cá, côn trùng, hoa lá, vật phẩm hang, tem), ảnh chụp (chế độ chụp ảnh), trang tổng kết mỗi mùa.

## 10. Dự án con và thứ tự

| # | Dự án con | Phụ thuộc |
|---|---|---|
| 1 | Xương sống: GameService, State và nâng cấp save, Rules lõi, dữ liệu JSON, đồng hồ mùa | — |
| 2 | Kinh tế: độ hiếm, loot, bảo hiểm, giá, trần ngày, tiền tệ mới | 1 |
| 3 | Khung nhiệm vụ, Sổ tay, nơi giao nhiệm vụ, nhập môn, trưởng thôn (`ScriptedHints`), thu hồi xe đạp | 1, 2 |
| 4 | Hang Bí Mật lát cắt: lối vào sau thác, tầng 1 (6–8 phòng, 1 trại, 4 bẫy), 5 hòm với 4 mini-game (khóa số, chuông nhớ nhịp, tranh trượt, nối ống), Quạt Ba Tiêu, Định thân pháp | 1, 2 |
| 5 | Chiến đấu tinh nghịch: thanh Lì, choáng, trói, công an, luật dân làng, ngất hài hước, hiệu ứng | 1, 2 |
| 6 | Kể chuyện + chương 1: màn tạo nhân vật, lời mở đầu, Bà nội và hội bạn, `Dialogue`, `Cutscene`, cảnh bà kể, `StoryRules`; ba truyền thuyết Cây gạo, Dinh thự hoang, Thú dữ trên núi | 1, 3, 5 |
| 7 | Phương tiện: xe đạp địa hình, diều lượn, thuyền thúng, Cân đẩu vân, cổng dịch chuyển | 3, 4 |
| 8 | Hang Bí Mật tầng 2–3 và các mini-game còn lại | 4 |
| 9 | Căn cứ bí mật | 2 |
| 10 | Truyền thuyết các chương sau (Cây đa, Hang sau thác…) | 6 |
| 11 | Lễ hội cuối mùa | 3, 9 |
| 12 | Album và nhật ký | 1 |

**Đợt triển khai đầu tiên** gồm các dự án 1–6, lập thành **6 kế hoạch nối tiếp** (1 → 2 → 3, 4, 5 → 6), mỗi kế hoạch xong thì game vẫn chạy và test vẫn qua, không để dở dang giữa chừng. Các dự án 7–12 mỗi cái có spec và kế hoạch riêng sau khi đợt đầu chạy ổn.

## 11. Nâng cấp save cũ

- Xu, vật phẩm, cấp, KN, kỹ năng, quan hệ, nhà, ruộng, xe đạp giữ nguyên.
- Ai đã có chiêu **Bay** được tặng **Cân đẩu vân** (không phải làm lại chuỗi).
- Đồ đang giữ (nanh sói, da sói…) giữ nguyên; chỉ giá bán theo bảng mới.
- Tiến độ 6 việc cố định hằng ngày bị bỏ; KN đã nhận giữ nguyên.
- Chuỗi 3 rương đang dở tiếp tục như cũ (thành tầng nhập môn); rương đã mở tính là xong.
- Save cũ không có `version` được coi là version 0; bộ nâng cấp 0 → 1 chạy một lần khi nạp.

## 12. Kiểm thử

- Mọi Rules có test headless trong `tests/`:
  - cấp phát thưởng; trần ngày; giảm giá bán; bảo hiểm hòm;
  - chấm mini-game; tính mùa và ngày; điều kiện nhiệm vụ; nâng cấp save.
- **Tính tái lập**: cùng seed thì cùng hòm, cùng loot, cùng đề câu đố.
- **Truyện**: test `StoryRules` đi hết từng truyền thuyết theo đúng thứ tự bước, không kẹt khi nạp lại save giữa chừng; mọi câu thoại tham chiếu tới nhân vật và nhiệm vụ có thật trong dữ liệu.
- **Không tấn công được dân làng**: test đòn và vũ khí trên NPC dân làng không gây hiệu ứng; thêm mục kiểm tra trong VerifyGame.
- **Kiểm tra trong game**: VerifyGame thêm các mục cho nhập môn, bảng tin, mở một hòm, bắt một kẻ gian, thu hồi xe đạp. Công cụ chụp ảnh dùng MCP `godot` (`capture`).
- **State chỉ đổi qua GameService**: một test quét mã nguồn, báo lỗi nếu script nào ngoài `game/core/` gọi thẳng các hàm ghi State (cộng xu, thêm vật phẩm, đánh dấu nhiệm vụ).
