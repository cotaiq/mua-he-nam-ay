# R1 — Đặc tả nội dung: Album sưu tập & Nhật ký

| | |
|---|---|
| Repo | `D:\game-spec` (clone của `D:\game`) |
| Nhánh | `feat/r1-album-spec` |
| HEAD khi viết | `d350e0b` |
| Ngày | 2026-11-14 |
| Người viết | @ProductSpec |
| Trạng thái | Đặc tả nội dung (docs-only) — **đã triển khai trong code W1.11–15** (`main` @ `baff801`; xem `TECH-PLAN.md` §8.1). Ngày 15/11 chốt lại chữ 2 chỗ cho khớp code (giữ code, sửa chữ): §1.9 A4 (chỉ 3 tab sở hữu kiểm id; `con_trung` "thấy là ghi", thoát kiểm) và §2.4 hàng 2 (guard cấm **ghi** ngoài `AlbumActions`; panel **đọc** qua `get_at` hợp lệ) |
| Phạm vi | Gói W1.11–W1.14 của `TECH-PLAN.md` §8.1: dữ liệu Album, hook 5 nguồn, Nhật ký |
| Liên quan | `PRD.md` AC-06.x/07.x/08.x/09.x, `TECH-PLAN.md` §6–§8.1, `UI-ALBUM.md` §5–§6 |

Mọi số dòng trong tài liệu này trỏ đúng HEAD `d350e0b`. Nếu file đã dịch dòng, tìm theo tên hàm ghi kèm.

---

## 0. Tóm tắt

| Hạng mục | Số lượng | Ghi chú |
|---|---|---|
| Tab sưu tập | 5 | `ca`, `hoa`, `con_trung`, `vat_pham_hang`, `tem` — khớp AC-06.2 |
| Tab Nhật ký | 1 | Tab thứ 6, dùng `profile/diary`, không phải nhóm sưu tập |
| Mục album | **40** | 8 mục/tab × 5 tab |
| Hook ghi album | 10 vị trí chèn | 8 nhóm nguồn, 10 dòng code thật (mục 2) |
| Mẫu câu Nhật ký | 9 loại sự kiện | 8–10 theo yêu cầu, mỗi câu có placeholder có kiểu |
| Mục "chết" | **0** | 40/40 mục có đường mở khoá kiểm được (mục 4) |
| AC khoá bằng test | 20 | AC-06.1→06.6, 07.1→07.5, 08.1→08.5, 09.1→09.4 (mục 5) |

**Ba câu chốt:**

1. Album là **sổ thành tích**, không phải túi đồ: mỗi mục chỉ ghi **lần đầu**, không đếm số lượng, không bán, không mất.
2. Mọi đường ghi đi qua **một cửa** `album_see` (AC-07.3). Chuỗi `core.data["profile"]["album"]` không xuất hiện ở **file nào** (kể cả `AlbumActions` — handler đi qua service path); guard cấm **ghi** path `profile/album/…` ngoài `AlbumActions`, còn panel **đọc** qua `get_at` để hiển thị là hợp lệ — cấm ghi, không cấm đọc (chốt 15/11, xem §2.4).
3. Nhật ký ghi **đúng 1 dòng/ngày**, chọn theo **độ ưu tiên** của sự kiện đáng kể nhất, chốt lúc **6:00 hôm sau** (AC-08.1).

### 0.1 Delta so với tài liệu đang có

Đây là phần **thay đổi phạm vi** — cần @Architect và @UI-Designer đọc trước khi làm.

| Tài liệu | Mục | Đang ghi | Đặc tả này chốt | Lý do |
|---|---|---|---|---|
| `UI-ALBUM.md` | §5.3 Tab Cá | 5 mục | **8 mục** | Yêu cầu R1: tối thiểu 8 mục/tab. Thêm 3 loài cá ở kênh (mục 1.10) |
| `UI-ALBUM.md` | §5.4 Hoa & cây | 7 mục | **8 mục** | Thêm `canh_hoa` (đã có trong `Items.DATA`) |
| `UI-ALBUM.md` | §5.5 Côn trùng | 5 mục | **8 mục** | 4 màu bướm có thật trong cảnh + đom đóm + 2 loại ong |
| `UI-ALBUM.md` | §5.7 Tem | 6 tem mùa | **8 tem cột mốc** | Tem mùa cần `season_close` (R3); 5/6 tem mùa sẽ **không mở được trong R1** → mục chết. Xem 4.4 |
| `PRD.md` | AC-06.4 | Mọi id có trong `items/materials/loot_tables` | 4 tab vật phẩm giữ nguyên luật; nhóm `tem` kiểm theo danh sách 8 mốc, không theo items | Tem không phải vật phẩm; nếu giữ nguyên câu chữ thì tab Tem không thể pass |
| `TECH-PLAN.md` | §6 schema | `profile/diary` (mảng 30 dòng) | Thêm `profile/diary_day` (bộ đệm trong ngày) | AC-08.1 cần biết "hôm nay có sự kiện gì" trước 6:00; mảng 30 dòng không giữ được dữ liệu đó |
| `TECH-PLAN.md` | §7 action | `album_see`, `diary_write` | Thêm `diary_note`, `album_tem_sync` | `diary_note` ghi bộ đệm; `album_tem_sync` dẫn xuất tem cột mốc (4.3) |
| `TECH-PLAN.md` | §6 WRITABLE | chưa có `profile/album/` | Thêm `profile/album/`, `profile/diary`, `profile/diary_day` | `LocalService.WRITABLE` hiện là `game/core/LocalService.gd:15` |

---

## 1. Schema `assets/data/album.json`

### 1.1 Cấu trúc

```json
{
  "version": 1,
  "tabs": [
    {"id": "ca", "name": "Cá", "order": 1, "columns": 4, "note": ""},
    {"id": "hoa", "name": "Hoa & cây", "order": 2, "columns": 4, "note": ""},
    {"id": "con_trung", "name": "Côn trùng", "order": 3, "columns": 4,
     "note": "Nhìn thấy là ghi. Không cần bắt."},
    {"id": "vat_pham_hang", "name": "Vật phẩm hang", "order": 4, "columns": 4, "note": ""},
    {"id": "tem", "name": "Tem", "order": 5, "columns": 3, "note": "Mỗi cột mốc một con tem. Tem dán vào sổ, không mua được."}
  ],
  "items": {
    "<id>": {
      "tab": "ca",
      "name": "Cá rô đồng",
      "desc": "Nhỏ mà chắc thịt, câu ở ao làng.",
      "source": "catch",
      "unlock": {"event": "fishing_land", "detail": "ao làng, cả ngày"},
      "order": 10,
      "tier": "thuong",
      "hint": "ao làng",
      "art": "album/ca/ca_ro"
    }
  }
}
```

**7 trường bắt buộc cho mỗi mục** (đúng yêu cầu): `id` (khoá), `tab`, `name`, `desc`, `source`, `unlock`, `order`.

| Trường | Kiểu | Luật |
|---|---|---|
| `id` | String | `snake_case`, duy nhất toàn file. Với 4 tab vật phẩm: **phải trùng id trong `Items.DATA` / `materials` / `pages` / loot** (AC-06.4) |
| `tab` | String | Một trong 5 id ở `tabs` |
| `name` | String | Tiếng Việt, ≤ 22 ký tự (card 1 dòng, `UI-ALBUM.md` §5.2) |
| `desc` | String | ≤ 70 ký tự, một câu, không spoil bí mật |
| `source` | String | `catch` \| `pick` \| `harvest` \| `sight` \| `chest` \| `milestone` |
| `unlock` | Dict | `{event: <id sự kiện>, detail: <gợi ý cho người chơi>}`. `event` phải thuộc danh sách 17 sự kiện ở 1.2 — test canh |
| `order` | int | Bội số 10, tăng dần **trong tab**. In sẵn thứ tự, không sắp lại theo "đã gặp" (`UI-ALBUM.md` §5.1) |
| `tier` | String | `thuong`\|`tot`\|`hiem`\|`quy`\|`huyen_thoai` — khớp `assets/data/rarity.json:3-9` |
| `hint` | String | Vùng gợi ý cho mục **chưa gặp** (AC-06.3). ≤ 18 ký tự |
| `art` | String | Khoá ảnh `album/<tab>/<id>`; rỗng = UI vẽ khung giấy + tên |

### 1.2 Danh sách 17 sự kiện mở khoá (đóng)

`AlbumRules` giữ const `EVENTS` đúng 17 giá trị này. `album.json` dùng ngoài danh sách → `DataStore.problems()` báo lỗi.

| # | event | Nghĩa | Nguồn phát |
|---|---|---|---|
| 1 | `fishing_land` | Câu được một loài cá | Fishing |
| 2 | `herb_pick` | Hái linh chi / lan rừng | Herbs |
| 3 | `farm_harvest` | Thu hoạch rau, lúa, bí | Farming |
| 4 | `fruit_pick` | Hái quả trên cây làng | SceneRebuilder |
| 5 | `enemy_drop` | Hạ một con có loot | Enemy |
| 6 | `butterfly_sight` | Thấy bướm (ban ngày) | SceneRebuilder |
| 7 | `butterfly_night` | Thấy bướm khi trời tối | SceneRebuilder |
| 8 | `firefly_sight` | Thấy đom đóm | SceneRebuilder |
| 9 | `bee_sight` | Thấy ong mật ở cây ong | SceneRebuilder |
| 10 | `swarm_sight` | Tổ ong vỡ, bị đuổi | Enemies |
| 11 | `chest_open` | Mở hòm trong hang | ChestActions → CaveChests |
| 12 | `album_open` | Mở sổ lần đầu | AlbumPanel |
| 13 | `story_done` | Nghe hết một truyện | StoryRunner |
| 14 | `first_catch` | Nhóm Cá có mục đầu tiên | `album_tem_sync` dẫn xuất |
| 15 | `first_herb` | Đã gặp linh chi hoặc lan rừng | `album_tem_sync` dẫn xuất |
| 16 | `first_harvest` | Đã gặp một loại rau/lúa | `album_tem_sync` dẫn xuất |
| 17 | `first_chest` | Nhóm Vật phẩm hang có mục đầu tiên | `album_tem_sync` dẫn xuất |

### 1.3 Bảng nội dung — Tab `ca` (8 mục)

| id | tên | mô tả ngắn | nguồn | điều kiện mở khoá (`unlock.detail`) | order | tier | hint |
|---|---|---|---|---|---|---|---|
| `ca_ro` | Cá rô đồng | Nhỏ mà chắc thịt, câu ở ao làng. | catch | ao làng, cả ngày | 10 | thuong | ao làng |
| `ca_diec` | Cá diếc | Mình dẹt, hay lượn ven bờ ao. | catch | ao làng, ban ngày | 20 | thuong | ao làng |
| `ca_tre` | Cá trê | Râu dài, chỉ ra kiếm ăn khi trời tối. | catch | ao làng, ban đêm | 30 | thuong | ao làng |
| `ca_chep` | Cá chép | Vảy vàng, thích nước chảy buổi sớm. | catch | ao làng hoặc chân thác, sáng sớm / chiều | 40 | tot | chân thác |
| `ca_loc` | Cá lóc | To và khoẻ, kéo cần rất nặng. | catch | kênh hoặc chân thác, cả ngày | 50 | hiem | kênh |
| `ca_bong` | Cá bống | Nhỏ xíu, núp trong hang đất bờ kênh. | catch | kênh, ban đêm | 60 | tot | kênh |
| `ca_thia` | Cá thia | Lấm tấm vảy bạc, nhanh chân. | catch | kênh, ban ngày | 70 | thuong | kênh |
| `ca_linh` | Cá linh | Mình thon, nổi lên lúc nước đứng. | catch | kênh, sáng sớm / chiều | 80 | quy | kênh |

5 mục đầu là id **đã có** trong `FishingRules.SPECIES` (`game/life/activities/FishingRules.gd:20-26`) và `Items.DATA` (`game/life/shops/Items.gd:5-9`). 3 mục cuối là **dữ liệu mới** — xem 1.10.

### 1.4 Bảng nội dung — Tab `hoa` (8 mục)

| id | tên | mô tả ngắn | nguồn | điều kiện mở khoá | order | tier | hint |
|---|---|---|---|---|---|---|---|
| `linh_chi` | Linh chi | Nấm đỏ bóng mọc trên vách đá cao. | pick | vách núi, ban ngày | 10 | hiem | vách núi |
| `lan_rung` | Lan rừng | Chùm hoa tím trắng bám đá. | pick | vách núi, ban ngày | 20 | tot | vách núi |
| `lua` | Lúa | Bó lúa chín vàng sau mùa gặt. | harvest | thửa ruộng nhà | 30 | thuong | ruộng nhà |
| `rau_muong` | Rau muống | Mớ rau xanh cắt buổi sớm. | harvest | luống rau nhà | 40 | thuong | vườn nhà |
| `cai` | Cải | Cây cải xanh mướt. | harvest | luống rau nhà | 50 | thuong | vườn nhà |
| `bi_ngo` | Bí ngô | Quả tròn nặng, vỏ vàng. | harvest | luống rau nhà | 60 | tot | vườn nhà |
| `xoai` | Xoài | Quả chín trên cây trong làng. | harvest | cây ăn quả trong làng | 70 | thuong | cây xoài |
| `canh_hoa` | Cánh hoa rừng | Cánh dày rơi xuống khi hoa cụp lại. | pick | hạ Hoa ăn thịt trong rừng sâu | 80 | hiem | rừng sâu |

Cả 8 id **đã có** trong `Items.DATA` (`game/life/shops/Items.gd:10-14`, `:41-42`, `:61`). Không thêm dữ liệu.

### 1.5 Bảng nội dung — Tab `con_trung` (8 mục)

| id | tên | mô tả ngắn | nguồn | điều kiện mở khoá | order | tier | hint |
|---|---|---|---|---|---|---|---|
| `buom_vang` | Bướm vàng | Cánh vàng như nắng sớm. | sight | thấy bướm vàng ban ngày | 10 | thuong | ven suối |
| `buom_hong` | Bướm hồng | Cánh hồng phấn, bay là là. | sight | thấy bướm hồng ban ngày | 20 | thuong | vườn nhà |
| `buom_trang` | Bướm trắng | Nhỏ, bay sát cỏ. | sight | thấy bướm trắng ban ngày | 30 | thuong | đồng cỏ |
| `buom_xanh` | Bướm xanh | Cánh xanh như da trời. | sight | thấy bướm xanh ban ngày | 40 | tot | bờ sông |
| `buom_dem` | Bướm đêm | Con bướm bay khi trời đã tối. | sight | thấy bất kỳ con bướm nào ban đêm | 50 | hiem | ban đêm |
| `dom_dom` | Đom đóm | Đốm sáng nhỏ lập loè trong bụi. | sight | ban đêm, đứng gần bờ nước | 60 | tot | bờ suối |
| `ong_mat` | Ong mật | Bầy ong rù rì quanh tổ trên cây. | sight | lại gần cây ong, ban ngày | 70 | thuong | cây ong |
| `ong_vo_to` | Ong vỡ tổ | Cả tổ ong nổi giận đuổi theo. | sight | chạm cây ong cho tổ vỡ | 80 | hiem | cây ong |

**Đây là tab duy nhất "nhìn thấy là ghi"** — không có cơ chế bắt côn trùng trong repo (đã rà toàn bộ `game/`), và `UI-ALBUM.md:419` đã chốt đúng như vậy. Bốn màu bướm là 4 màu **có thật** trong cảnh: `SceneRebuilder.gd:3490`.

### 1.6 Bảng nội dung — Tab `vat_pham_hang` (8 mục)

| id | tên | mô tả ngắn | nguồn | điều kiện mở khoá | order | tier | hint |
|---|---|---|---|---|---|---|---|
| `da_mau` | Đá màu | Viên đá vân đỏ vàng trong hang. | chest | hòm Thường trở lên | 10 | thuong | hang sau thác |
| `day_thung` | Dây thừng | Cuộn dây gai còn chắc. | chest | hòm Tốt trở lên | 20 | tot | hang sau thác |
| `ngoc_hang` | Ngọc hang | Viên đá trong như thuỷ tinh. | chest | hòm Hiếm trở lên | 30 | hiem | hang sau thác |
| `keo_lac` | Kẹo lạc | Gói kẹo ai bỏ quên trong hòm. | chest | hòm Tốt trở lên | 40 | thuong | hang sau thác |
| `dinh_than` | Trang: Định thân | Trang bí kíp vẽ người đứng im. | chest | hòm c2, c3 hoặc c5 | 50 | quy | hòm có khoá số |
| `quat_ba_tieu` | Trang: Quạt Ba Tiêu | Trang cuối của bí kíp quạt lá chuối. | chest | hòm c5 (Hiếm) | 60 | huyen_thoai | hòm cuối hang |
| `sat_vun` | Sắt vụn | Đinh, bản lề, lò xo cũ. | chest | hòm Thường / Tốt | 70 | thuong | hang sau thác |
| `go` | Gỗ | Tấm ván cũ ai đó để lại trong hang. | chest | hòm Thường / Tốt | 80 | thuong | hang sau thác |

6 id đầu **đã có** trong `loot_tables.json` + `chests.json` (`assets/data/loot_tables.json:6-10`, `assets/data/chests.json:6-9`). `sat_vun` và `go` đã có trong `assets/data/materials.json:6` và `:5` nhưng **chưa rơi ở hòm nào** → thêm 2 dòng loot (1.10).

### 1.7 Bảng nội dung — Tab `tem` (8 mục)

| id | tên | mô tả ngắn | nguồn | `unlock.event` | điều kiện mở khoá | order | tier |
|---|---|---|---|---|---|---|---|
| `tem_khai_so` | Tem khai sổ | Con tem đầu tiên, dán khi mở sổ lần đầu. | milestone | `album_open` | mở Album lần đầu | 10 | thuong |
| `tem_ca_dau` | Tem con cá đầu | Con cá đầu tiên câu được. | milestone | `first_catch` | nhóm Cá có ≥ 1 mục | 20 | tot |
| `tem_hoa_dau` | Tem bông hoa đầu | Bông hoa đầu tiên hái trên vách đá. | milestone | `first_herb` | đã gặp `linh_chi` hoặc `lan_rung` | 30 | tot |
| `tem_vuon_dau` | Tem vụ gặt đầu | Vụ rau đầu tiên thu hoạch. | milestone | `first_harvest` | đã gặp `lua`/`rau_muong`/`cai`/`bi_ngo` | 40 | tot |
| `tem_hom_dau` | Tem chiếc hòm đầu | Chiếc hòm đầu tiên mở được trong hang. | milestone | `first_chest` | nhóm Vật phẩm hang có ≥ 1 mục | 50 | hiem |
| `tem_truyen_cay_gao` | Tem Cây Gạo | Nghe hết chuyện cây gạo. | milestone | `story_done` | `story/cay_gao.done == true` | 60 | quy |
| `tem_truyen_dinh_thu` | Tem Đình Thuỷ | Nghe hết chuyện đình thuỷ. | milestone | `story_done` | `story/dinh_thu.done == true` | 70 | quy |
| `tem_truyen_soi` | Tem Sói Đầu Đàn | Nghe hết chuyện sói đầu đàn. | milestone | `story_done` | `story/soi_dau_dan.done == true` | 80 | huyen_thoai |

Tem ở đây là **tem sưu tầm dán sổ**, KHÔNG phải tiền tệ `season/stamps`. Hai thứ trùng tên nhưng khác nguồn — đúng nguyên tắc "một câu hỏi, một nguồn sự thật" của `TECH-PLAN.md` §6. Lý do đổi khỏi "6 tem mùa": xem 4.4.

### 1.8 Ví dụ đầy đủ một mục

```json
"ca_tre": {
  "tab": "ca",
  "name": "Cá trê",
  "desc": "Râu dài, chỉ ra kiếm ăn khi trời tối.",
  "source": "catch",
  "unlock": {"event": "fishing_land", "detail": "ao làng, ban đêm"},
  "order": 30,
  "tier": "thuong",
  "hint": "ao làng",
  "art": "album/ca/ca_tre"
}
```

### 1.9 Luật kiểm dữ liệu (nối vào `DataStore.problems()`)

`game/core/DataStore.gd:64` là cổng duy nhất (ADR-07). Thêm `_album_problems()` gọi trong `problems()`, kiểm:

| # | Luật | Nếu sai |
|---|---|---|
| A1 | `tabs` đúng 5 id, `order` 1..5 không trùng | `album: tabs must be ca/hoa/con_trung/vat_pham_hang/tem` |
| A2 | Mỗi `items` có đủ 7 trường bắt buộc + `tier` hợp lệ | `album: <id> is missing <field>` |
| A3 | `tab` của mục tồn tại trong `tabs` | `album: <id> names an unknown tab` |
| A4 | **3 tab sở hữu** (`ca`, `hoa`, `vat_pham_hang`): id ∈ `Items.DATA` ∪ `materials` ∪ `pages` ∪ id mà `loot_tables` bơm ra. Tab `con_trung` là "nhìn thấy là ghi" — id côn trùng không nằm trong `Items`/loot nên **không áp** kiểm sở hữu; đường mở của tab kiểm bằng hook test (chốt 15/11, giữ code W1.11) | `album: <id> is not an item, material or loot id` (AC-06.4) |
| A5 | Tab `tem`: id phải có tiền tố `tem_` và thuộc 8 id ở 1.7 | `album: <id> is not a known milestone stamp` |
| A6 | `unlock.event` ∈ 17 sự kiện ở 1.2 | `album: <id> names an unknown event` |
| A7 | Mỗi tab ≥ 8 mục | `album: tab <id> has <n> items, need 8` |
| A8 | `order` không trùng trong cùng tab | `album: <id> reuses order <n>` |
| A9 | `hint` không rỗng với mục chưa mở sẵn | `album: <id> has no hint` |

### 1.10 Dữ liệu phải thêm (không thuộc commit docs này)

| File | Thay đổi | Vì sao | Rủi ro |
|---|---|---|---|
| `game/life/activities/FishingRules.gd:20-26` | Thêm 3 loài **chỉ ở kênh**: `ca_bong` (night), `ca_thia` (day), `ca_linh` (morning_evening) | Tab Cá đủ 8 | Phải **chỉ ở `canal`**: `tests/test_fishing_rules.gd:31-58` chốt cứng tập loài ở ao và chân thác. Thêm loài ở `pond`/`falls` là đỏ test |
| `game/life/shops/Items.gd:5-9` | 3 dòng `ca_bong` (12 xu), `ca_thia` (14), `ca_linh` (16), `kind: "fish"` | `Items.name_of` + `give_item` cần id | Không có id trong `Items.DATA` thì `give_item` trả 0 và cá "rơi mất" |
| `assets/data/loot_tables.json:6-7` | Thêm `{"kind":"material","id":"sat_vun","min":1,"max":2}` vào `thuong`; `{"kind":"material","id":"go","min":1,"max":2}` vào `tot` | 2 mục hang có đường rơi | `chest_problems_in` chỉ kiểm page/material id — 2 id này đã có trong `materials.json` nên pass |

Cân nhắc thay thế nếu đội không muốn sửa `FishingRules`: bỏ 3 loài mới và chấp nhận tab Cá **6 mục**. Khi đó A7 phải hạ xuống 6 cho riêng tab `ca` và ghi rõ trong PRD. **Đặc tả này chọn 8** theo yêu cầu R1.

---

## 2. Năm nguồn → hook thật trong repo

### 2.1 Bảng tổng — 10 vị trí chèn + 1 dẫn xuất

| # | Nguồn | Hook (file:dòng) | Hàm | Mở mục album |
|---|---|---|---|---|
| 1 | Câu cá | `game/life/activities/Fishing.gd:571` → chèn sau **`:584`**, trước `:585` | `_land_fish()` | 8 mục `ca/*` |
| 2 | Hái hoa, nấm | `game/mountain/Herbs.gd:760` → chèn sau **`:776`** | `interact()` | `linh_chi`, `lan_rung` |
| 3 | Vườn nhà | `game/life/farm/Farming.gd:248` → chèn sau **`:253`** | `perform()` nhánh `harvest` | `lua`, `rau_muong`, `cai`, `bi_ngo` |
| 4 | Hái quả | `SceneRebuilder.gd:1839` → chèn sau **`:1851`** | `_pick_fruit()` | `xoai` |
| 5 | Hạ thú có loot | `game/Enemy.gd:802` → chèn sau **`:806`** | `_drop_loot()` | `canh_hoa` |
| 6 | Nhìn côn trùng | `SceneRebuilder.gd:3614` (bướm), `:3639` (đom đóm), `:3336` (ong mật) | `_update_ambience()`, `_update()` | 7 mục `con_trung/*` trừ `ong_vo_to` |
| 7 | Tổ ong vỡ | `game/Enemies.gd:128` → chèn sau **`:133`** | `spawn_swarm()` | `ong_vo_to` |
| 8 | Mở hòm hang | `game/cave2/CaveChests.gd:212` → chèn ngay sau **`:212`** | `_on_events()` | 8 mục `vat_pham_hang/*` |
| 9 | Tem cột mốc | `game/core/actions/AlbumActions.gd` (mới) | `album_tem_sync` | 8 mục `tem/*` |

### 2.2 Chi tiết từng hook

**(1) Câu cá — `game/life/activities/Fishing.gd:571` `_land_fish()`**

```gdscript
578: 	var name_vi := Items.name_of(species)
579: 	var added: int = game.give_item(species, 1, false)
580: 	if added <= 0:
581: 		game._toast("Túi đầy! Thả cá về ao.")
...
584: 		return
585: 	game.award_xp(...)
```

Chèn sau `:584` (đã chắc chắn cá vào túi), trước `:585`:

```gdscript
AlbumHooks.note(game, "ca", species, _place_name(spot))
```

- `species` là id thật từ `FishingRules.SPECIES` (`game/life/activities/FishingRules.gd:20`).
- `spot` là `"pond"|"canal"|"falls"` từ `FishingRules.spot_type()` (`game/life/activities/FishingRules.gd:52`) → map sang chữ: `ao làng` / `kênh` / `chân thác`.
- Không ghi khi `added <= 0`: câu hụt vì túi đầy thì không phải "đã gặp".

**(2) Hái hoa, nấm — `game/mountain/Herbs.gd:760` `interact()`**

```gdscript
774: 		var added: int = game.give_item(id, 1, false)
775: 		if added > 0:
776: 			game._toast("Hái được %s!" % item_name)
```

Chèn sau `:776`, **trong nhánh `added > 0`**: `AlbumHooks.note(game, "hoa", id, "vách núi")`. `id` là `linh_chi` hoặc `lan_rung` (hai mảng `linh_chi`/`lan_rung` trong file).

**(3) Vườn nhà — `game/life/farm/Farming.gd:248` `perform()`**

```gdscript
248: 		"harvest":
249: 			var y: Dictionary = FarmRules.harvest_yield(rng)
...
252: 			if game != null and game.has_method("give_item"):
253: 				got = game.give_item(crop, n, false)
```

Chèn sau `:253` với điều kiện `got > 0`: `AlbumHooks.note(game, "hoa", crop, "vườn nhà")`. `crop` ∈ `lua|rau_muong|cai|bi_ngo` (`FarmRules.CROPS`). Hái rau không phải "trồng" nên vẫn tính là gặp.

**(4) Hái quả — `SceneRebuilder.gd:1839` `_pick_fruit()`**

```gdscript
1851: 	var added: int = give_item("xoai", 1, false)
```

Chèn sau `:1851` khi `added > 0`: `AlbumHooks.note(self, "hoa", "xoai", "cây xoài")`. Đây là chỗ duy nhất trong repo phát `xoai` (đã grep `xoai` toàn repo).

**(5) Hạ thú có loot — `game/Enemy.gd:802` `_drop_loot()`**

```gdscript
803: 	var loot: Dictionary = cfg.get("loot", {})
804: 	for id in loot:
805: 		if game.has_method("give_item"):
806: 			game.give_item(str(id), int(loot[id]))
```

Chèn sau `:806`: nếu `id == "canh_hoa"` → `AlbumHooks.note(game, "hoa", "canh_hoa", "rừng sâu")`. Chỉ 1 id này thuộc album; các loot khác (nanh sói, da gấu…) không nằm trong 40 mục nên bỏ qua — **không** ghi tràn.

**(6) Côn trùng — ba vòng lặp mỗi khung hình**

| Sinh vật | Dòng cập nhật | Cách nhận biết |
|---|---|---|
| Bướm (12 con, 4 màu) | `SceneRebuilder.gd:3614-3621` | Khoảng cách phẳng người ↔ `b.node.position` ≤ **6 m** |
| Đom đóm | `SceneRebuilder.gd:3638-3644` (chỉ chạy khi `night`) | ≤ **8 m** tới một `f.node.position` |
| Ong mật | `SceneRebuilder.gd:3336-3343` | ≤ **8 m** tới `BEE_TREE` (`SceneRebuilder.gd:33`), và `not night` |

Cần **thêm 1 trường** vào dict bướm tại `SceneRebuilder.gd:3510`:

```gdscript
butterflies.append({"node": b, "left": pair[0], "right": pair[1],
  "anchor": spot, "phase": randf(), "speed": 0.5 + randf() * 0.4,
  "r": 1.6 + randf() * 1.8, "color": spot_i % 4})
```

`spot_i % 4` chính là chỉ số màu đang dùng ở `:3505` (`butterfly_colors[spot_i % 4]`), nên `color` 0..3 ↔ vàng/hồng/trắng/xanh.

Luật chọn id:

```
nếu night:            id = "buom_dem"                      (bất kể màu)
ngược lại:            id = ["buom_vang","buom_hong","buom_trang","buom_xanh"][color]
```

Mỗi con bướm chỉ ghi **một lần/phiên** (cờ `b.seen := true`) để không gọi service 60 lần/giây. Bướm hiện bay cả ngày lẫn đêm (vòng lặp `:3614` không gate `night`) — đặc tả dùng đúng thực tế đó làm mục `buom_dem`, **không cần thêm code sinh vật**.

**(7) Tổ ong vỡ — `game/Enemies.gd:128` `spawn_swarm()`**

```gdscript
132: 	spawn("swarm", pos + Vector3(0.0, 1.5, 0.0))
133: 	game._toast("Tổ ong vỡ! Chạy mau hoặc dùng chưởng!", true)
```

Chèn sau `:133`: `AlbumHooks.note(game, "con_trung", "ong_vo_to", "cây ong")`. Hàm này được gọi từ `SceneRebuilder.gd:1612-1613` khi người chơi lắc cây ong trong bán kính 3,5 m. Loại ong là `swarm` trong `game/EnemyTypes.gd:11`.

**(8) Mở hòm hang — `game/cave2/CaveChests.gd:212` `_on_events()`**

```gdscript
212: func _on_events(events: Array) -> void:
213: 	for e in events:
214: 		if str(e.get("type", "")) == "set" and str(e.get("path", "")).begins_with(CHEST_PATH):
215: 			_sync_all(true)
216: 			return
```

**Chèn ngay sau `:212`** — đầu hàm, **trước** vòng lặp `:213` (nhánh `:214-216` có `return` sớm, chèn sau đó thì không bao giờ chạy):

```gdscript
for e in events:
    if str(e.get("type", "")) == "grant":
        AlbumHooks.note(game, "vat_pham_hang", str(e.get("id", "")), "hang sau thác")
```

`events` ở đây là **events đã apply** do `LocalService` phát (`game/core/LocalService.gd:57`), nên id đã là id thật đã trao. Nguồn sinh: `ChestActions._open_events()` `game/core/actions/ChestActions.gd:192`, roll ở `:194`, grant ở `:197-219`. Hook ở client (không phải trong handler) là **bắt buộc**: gọi `service.request` từ trong handler sẽ đệ quy vào chính `request_now` đang chạy.

**(9) Tem cột mốc — dẫn xuất, không có hook nguồn**

Xem 4.3. Không thêm điểm chèn nào ngoài `album_tem_sync` gọi từ 2 chỗ: `AlbumPanel.open()` và `WorldPulse._on_new_day()` (`game/world/WorldPulse.gd:86`).

### 2.3 Một cửa ghi: `AlbumHooks.note()`

Mọi hook ở trên gọi **đúng một hàm**, đặt trong `game/core/actions/AlbumActions.gd`:

```gdscript
# Ghi một lần gặp + một dòng nhật ký. Không ném lỗi: album là thứ phụ,
# không được làm hỏng câu cá hay mở hòm.
static func note(game, kind: String, id: String, place: String) -> void:
    var svc = game.get("service")
    if svc == null:
        return
    var r: Dictionary = svc.request("album_see", {"kind": kind, "id": id, "place": place})
    if bool(r.get("is_new", false)):
        svc.request("diary_note", {"key": DiaryRules.key_for(kind, id), "args": DiaryRules.args_for(kind, id, place)})
```

Vì sao một cửa:

- AC-07.3 chỉ cần **một** chỗ gọi `album_see`; 10 điểm chèn gọi cùng một hàm.
- Khi `NetService` xuất hiện (ADR sau R1), chỉ hàm này phải đổi sang `await`; 10 call-site không đổi.
- `LocalService.request()` hiện **đồng bộ** (`game/core/GameService.gd:24-25`), nên gọi từ hàm `void` không cần `await`. Đây là ràng buộc của R1, ghi vào rủi ro (mục 6).

```mermaid
sequenceDiagram
    participant S as Nguồn (Fishing/Herbs/Farm/Scene/Enemy/Chest)
    participant H as AlbumHooks.note()
    participant V as GameService
    participant St as CoreState
    S->>H: kind, id, place
    H->>V: request("album_see", {kind,id,place})
    V->>St: đọc profile/album/<kind>/<id>
    alt chưa có
        V->>St: put {day, place} (chỉ 1 lần)
        V-->>H: {ok, is_new:true, completion:{seen,total}}
        H->>V: request("diary_note", {key, args})
        V-->>S: toast "Đã ghi vào bộ sưu tập: …"
    else đã có
        V-->>H: {ok, is_new:false}
        Note over H: không ghi, không toast (AC-07.4)
    end
```

### 2.4 Những gì KHÔNG được làm (test grep canh)

| Cấm | Vì sao | Cách canh |
|---|---|---|
| Chuỗi `core.data["profile"]["album"]` ở **mọi** file (kể cả `AlbumActions` — handler đi qua service path) | AC-07.3 | `test_album_guards.gd` đọc text mọi `game/**/*.gd`, fail nếu gặp chuỗi |
| **Ghi** album (`put`/`add`/`set_at`/`add_int`/`erase` path `profile/album/…`) từ nơi khác | hai nguồn sự thật | cùng test trên: chỉ `AlbumActions.gd` được **ghi**. Panel **đọc** qua `get_at`/`DataStore` khi mở để hiển thị là **hợp lệ** — luật một cửa cấm ghi, không cấm đọc (chốt 15/11: giữ code W1.13, sửa chữ hàng này; bản cũ nói "chỉ `AlbumActions.gd` được chứa chuỗi `profile/album/`" — sai vì guard cấm *lời gọi ghi*, không cấm đọc) |
| Gọi `album_see` với id dựng từ chuỗi người chơi nhập | AC-07.5 | `AlbumRules.valid(kind, id)` kiểm id ∈ `album.json` |
| Toast khi `is_new == false` | AC-07.4 | `test_album_actions.gd::test_second_catch_is_silent` |
| Ghi khi túi đầy / câu hụt | mục "đã gặp" phải là đã có thật | 3 hook đầu đều đặt sau `added > 0` |

---

## 3. Nhật ký

### 3.1 Schema `assets/data/diary.json`

```json
{
  "version": 1,
  "keep": 30,
  "events": {
    "caught_fish": {
      "priority": 90,
      "merge": "count_max_kg",
      "text": "Trời {weather}. Câu được {n} con cá; con to nhất là {fish}, {kg} kg.",
      "args": {"n": "int", "fish": "item", "kg": "float1"}
    }
  }
}
```

| Trường | Luật |
|---|---|
| `keep` | Số dòng giữ lại; AC-08.3 chốt **30** |
| `priority` | 0–100, cao thắng. Trùng priority → sự kiện đến trước thắng (tất định) |
| `merge` | `count` (cộng `n`) hoặc `count_max_kg` (cộng `n`, giữ `kg` lớn nhất và `fish` đi kèm) |
| `text` | Mẫu câu tiếng Việt, placeholder trong `{}` |
| `args` | Kiểu từng placeholder: `int`, `float1`, `item` (id → tên qua `Items.name_of`/`material_name`), `text` (chuỗi đã dịch) |

`{weather}` là placeholder **dùng chung**, không khai trong `args` của từng event: lấy từ `SeasonRules.weather(cfg, index, day, storm)` (`game/core/SeasonRules.gd:67`), với `cfg = load_config()` (`:12`) và `index/day/storm` từ `info()` (`:27`); map `nang|mua|nom` → `nắng|mưa|gió nồm`.

### 3.2 Chín mẫu câu

| key | priority | mẫu câu | placeholder | ghi bởi |
|---|---|---|---|---|
| `story_done` | 95 | `Trời {weather}. Nghe hết chuyện {story}.` | `story: text` | `game/story/StoryRunner.gd:276` sau `story_step` cuối |
| `caught_fish` | 90 | `Trời {weather}. Câu được {n} con cá; con to nhất là {fish}, {kg} kg.` | `n: int`, `fish: item`, `kg: float1` | hook (1) |
| `opened_chest` | 85 | `Trời {weather}. Mở hòm trong hang, nhận được {loot}.` | `loot: text` | hook (8) |
| `fainted` | 80 | `Trời {weather}. Bị {enemy} đuổi, ngất giữa đường; tỉnh dậy đã thấy mình ở nhà.` | `enemy: text` | `game/Combat.gd:597` sau `faint_drop` |
| `picked_herb` | 70 | `Trời {weather}. Hái được {herb} trên vách đá.` | `herb: item` | hook (2) |
| `harvested` | 65 | `Trời {weather}. Vườn nhà thu được {n} {crop}.` | `n: int`, `crop: item` | hook (3) |
| `school_day` | 60 | `Trời {weather}. Ở lớp 3A, làm đúng {correct}/{total} câu.` | `correct: int`, `total: int` | `game/life/school/SchoolDay.gd:159` `finish_lesson()` |
| `picked_fruit` | 55 | `Trời {weather}. Hái được một quả {fruit} trên cây trong làng.` | `fruit: item` | hook (4) |
| `new_album` | 50 | `Trời {weather}. Dán thêm {n} mục vào sổ, có {first}.` | `n: int`, `first: item` | `AlbumHooks.note()` khi `is_new` |

9 loại — nằm trong khoảng 8–10. Không có mẫu nào chứa câu cứng trong code (AC-08.4).

### 3.3 Luật chọn dòng và mốc 6:00

**Bộ đệm trong ngày** — `profile/diary_day` (mới, xem delta 0.1):

```json
{"day": 812, "key": "caught_fish", "args": {"n": 3, "fish": "ca_loc", "kg": 2.4}}
```

| Bước | Ai | Luật |
|---|---|---|
| 1 | `diary_note` (mỗi sự kiện) | Nếu `diary_day.day != day()` → thay bằng `{day, key, args}`. Nếu cùng key → merge theo `merge`. Nếu key khác và priority cao hơn → thay. Ngược lại → bỏ |
| 2 | `diary_write` (6:00) | Nếu `diary_day.day == day() - 1` → append `{day, key, args}` vào `profile/diary`, cắt còn 30 dòng đầu-cũ, xoá `diary_day` |
| 3 | `diary_write` khi lỡ nhiều ngày | `diary_day.day < day() - 1` → vẫn append (ngày đó có sự kiện thật); các ngày trống ở giữa không có dòng (AC-08.2) |

**Ai gọi `diary_write`:** `WorldPulse._on_new_day()` (`game/world/WorldPulse.gd:86`), sau `await svc.request("world_new_day")` ở `:90`. `new_day` phát từ `SceneRebuilder.gd:3729`, và "ngày" là `GameClock.core_day_index()` (`game/life/GameClock.gd:65`) — mốc 6:00 có sẵn, không phải viết lại.

### 3.4 Ví dụ 3 ngày (đúng AC-08.5)

| Ngày | Sự kiện | `diary_day` cuối ngày | Dòng trong `profile/diary` |
|---|---|---|---|
| 812 | Câu 3 cá (nặng nhất 2,4 kg), hái 1 rau muống | `caught_fish {n:3, fish:ca_loc, kg:2.4}` | `{day:812, key:"caught_fish", …}` |
| 813 | không có gì | — | (không thêm dòng) |
| 814 | Mở hòm c2 (được trang Định thân) | `opened_chest {loot:"1 trang Định thân"}` | `{day:814, key:"opened_chest", …}` |

Kết quả: **2 dòng**, thứ tự 812 → 814, nội dung theo mẫu. Đây chính là ca test của AC-08.5.

---

## 4. Trạng thái mở khoá

### 4.1 Phân loại

| Loại | Số mục | Nghĩa |
|---|---|---|
| **Mở sẵn** | 1 | Có ngay khi mở sổ lần đầu, không cần chơi |
| **Theo tiến trình (hook)** | 32 | Do 10 vị trí chèn ở mục 2 phát ra |
| **Dẫn xuất (không hook riêng)** | 7 | `album_tem_sync` đọc state đã có mà suy ra |

### 4.2 Mục mở sẵn

| id | Điều kiện | Ghi vào lúc | Ngày ghi |
|---|---|---|---|
| `tem_khai_so` | Luôn đúng, một lần cho mỗi save | `AlbumPanel.open()` lần đầu → `album_tem_sync` | `day = day()` hiện tại |

Chỉ **một** mục mở sẵn. Lý do: mở sẵn nhiều hơn là tặng thành tích, làm hỏng cảm giác "trang đầu trống, mình tự dán". `tem_khai_so` là ngoại lệ vì nó **là** hành động mở sổ.

### 4.3 Bảy mục dẫn xuất (tem)

`album_tem_sync` chạy 2 lần: khi mở Album, và mỗi `new_day`. Idempotent — đã có thì không ghi, không toast.

| id | Điều kiện đọc từ state | State đọc |
|---|---|---|
| `tem_ca_dau` | `profile/album/ca` có ≥ 1 khoá | `album_see` |
| `tem_hoa_dau` | có `linh_chi` **hoặc** `lan_rung` | `album_see` |
| `tem_vuon_dau` | có 1 trong `lua|rau_muong|cai|bi_ngo` | `album_see` |
| `tem_hom_dau` | `profile/album/vat_pham_hang` có ≥ 1 khoá | `album_see` |
| `tem_truyen_cay_gao` | `story/cay_gao.done == true` | `story` |
| `tem_truyen_dinh_thu` | `story/dinh_thu.done == true` | `story` |
| `tem_truyen_soi` | `story/soi_dau_dan.done == true` | `story` |

### 4.4 Vì sao Tem đổi từ "6 tem mùa" sang "8 tem cột mốc"

| Phương án | Số mục R1 | Mở được trong R1 | Kết luận |
|---|---|---|---|
| 6 tem mùa (`assets/data/seasons.json:10-17`) | 6 | **1** (mùa đang chơi) | 5 mục chết tới khi chơi đủ 175 ngày — vi phạm "không có mục chết" |
| 6 tem mùa + 2 | 8 | 1 | vẫn 5 mục chết |
| **8 tem cột mốc** | **8** | **8** | chọn |

Tem mùa **không bị bỏ**: dời sang R3 cùng `season_close` (`TECH-PLAN.md` §6, `profile/season_summary`). Khi đó tab Tem thành 8 + 6 = 14, vẫn đúng luật ≥ 8. Ghi vào `UI-ALBUM.md` §5.7 câu mới: *"Mỗi cột mốc một con tem. Tem dán vào sổ, không mua được."*

### 4.5 Bảng kiểm "không mục chết" (40/40)

| Tab | Mục | Đường mở | Kiểm bằng |
|---|---|---|---|
| `ca` | 8 | câu cá ở ao/kênh/chân thác | `test_album_hooks.gd` (mỗi loài 1 lần câu thật) |
| `hoa` | 8 | Herbs ×2, Farming ×4, quả ×1, loot ×1 | `test_album_hooks.gd` |
| `con_trung` | 8 | 4 màu bướm + bướm đêm + đom đóm + ong mật + tổ vỡ | `test_album_hooks.gd` (dựng cảnh thật, không mock) |
| `vat_pham_hang` | 8 | 5 hòm c1..c5 với seed cố định | `test_album_hooks.gd` + `test_chest_actions.gd` |
| `tem` | 8 | 1 mở sẵn + 7 dẫn xuất | `test_album_actions.gd::test_tem_sync` |

Test A7 ở 1.9 là chốt cứng: thiếu 1 mục là đỏ, nên không thể lặng lẽ tụt xuống 7.

---

## 5. AC khoá bằng test

### 5.1 Bảng AC → test

| AC | Loại | Test / cổng | Nội dung kiểm |
|---|---|---|---|
| AC-06.1 | [G] | `tools/verify/CheckAlbum.gd` | Từ Sổ tay (`JournalPanel.TABS`, `game/quest/JournalPanel.gd:25`) mở được tab Bộ sưu tập, không cần điều kiện tiến trình |
| AC-06.2 | [G] | `test_album_panel.gd` | Đúng 6 tab dọc, đúng thứ tự, mỗi tab sưu tập hiện `đã gặp / tổng`; "Tổng kết mùa" là nút chân rail, không phải tab |
| AC-06.3 | [G] | `test_album_panel.gd` | Mục đã gặp: tên + ảnh + ngày. Mục chưa gặp: `name == ""`, có `hint`, không lộ ảnh |
| AC-06.4 | [T] | `test_album_rules.gd::test_ids_exist` + `test_data_store.gd::test_no_data_problems` | Mọi id 4 tab vật phẩm có trong `Items`/`materials`/loot; id tab tem thuộc 8 mốc; `DataStore.problems()` rỗng |
| AC-06.5 | [T] | `test_album_rules.gd` | Gặp 2 lần đếm 1; `completion()` đúng 0/50/100%; state hỏng (null, chuỗi, mảng) không crash |
| AC-06.6 | [G] | `test_album_panel.gd::test_busy_gate` | Đang hội thoại (`Dialogue.is_playing()`, `game/story/Dialogue.gd:140`), đang câu đố (`PuzzleHost.is_open()`, `game/puzzle/PuzzleHost.gd:48`), đang súng sơn (`paintball_gun.active()`, `SceneRebuilder.gd:505`) → panel không mở, không pause chồng |
| AC-07.1 | [G] | `test_album_hooks.gd::test_first_catch` | Câu lần đầu → `profile/album/ca/<id> = {day, place}`; câu lần 2 `day` không đổi |
| AC-07.2 | [G] | `test_album_hooks.gd` (4 case) | Hoa, côn trùng, hòm, tem — mỗi nguồn ghi đúng nhóm |
| AC-07.3 | [M] | `test_album_guards.gd` (3 grep) | Chuỗi `core.data["profile"]["album"]` **không xuất hiện ở file nào** (kể cả `AlbumActions.gd`); `put`/`add`/`set_at`/`add_int`/`erase` path `profile/album/…` và lời gọi `album_see` chỉ nằm trong `AlbumActions.gd`; panel đọc qua `get_at` để hiển thị là hợp lệ (cấm ghi, không cấm đọc) |
| AC-07.4 | [G] | `test_album_actions.gd::test_toast_once` | Mục mới → 1 toast đúng tên; đã có → 0 toast |
| AC-07.5 | [T] | `test_album_actions.gd::test_bad_kind_and_id` | `kind`/`id` lạ → `{ok:false}`, state không đổi, không crash |
| AC-08.1 | [G] | `test_diary.gd::test_one_line_next_morning` | Ngày có 3 sự kiện → sau rollover đúng **1** dòng cho ngày đó |
| AC-08.2 | [T] | `test_diary.gd::test_empty_day_no_line` | Ngày không `diary_note` → không dòng |
| AC-08.3 | [M] | `test_diary.gd::test_keep_30` | 31 ngày → 30 dòng, dòng cũ nhất bị cắt |
| AC-08.4 | [M] | `test_diary.gd::test_templates_in_data` | Mẫu câu nằm trong `diary.json`; grep `game/` không có câu nhật ký nào |
| AC-08.5 | [T] | `test_diary.gd::test_three_days` | 3 ngày có/không/có → 2 dòng, đúng thứ tự, đúng nội dung (đúng ca ở 3.4) |
| AC-09.1 | [T] | `test_save_v5.gd::test_v4_migrates` | `SaveGame.VERSION == 5`; save v4 đầy đủ → migrate, không mất xu/cấp/vật phẩm/nhiệm vụ/truyền thuyết |
| AC-09.2 | [T] | `test_save_v5.gd::test_round_trip` | Ghi → đọc → so sánh, gồm `profile/album` + `profile/diary` + `profile/diary_day` |
| AC-09.3 | [G] | `test_save_v5.gd::test_corrupt_keeps_bak` | Save hỏng → vào được bằng save mới, giữ `.bak` |
| AC-09.4 | [T] | `test_save_v5.gd` | Phủ 4 ca: v4 đầy đủ, v4 thiếu khoá `album`/`diary`, v5 round-trip, file rác |

### 5.2 Test mới phải viết

| File | Case dự kiến | Ghi chú |
|---|---|---|
| `tests/core/test_album_rules.gd` | ~14 | Thuần rules + data; không cần scene |
| `tests/core/test_album_actions.gd` | ~10 | Qua `LocalService`, có `Events`; gồm `album_tem_sync` |
| `tests/core/test_album_hooks.gd` | ~8 | Dựng Fishing/Herbs/Farming/CaveChests thật như `test_herbs.gd` đang làm; côn trùng dựng `SceneRebuilder` mức tối thiểu |
| `tests/core/test_album_guards.gd` | 3 | Grep text nguồn (AC-07.3, 2 luật ở 2.4) |
| `tests/core/test_diary.gd` | ~10 | 9 mẫu + 5 AC-08 |
| `tests/core/test_save_v5.gd` | ~6 | Theo khuôn `tests/core/test_save_v4.gd` |
| `tests/test_album_panel.gd` | ~8 | 6 tab, trạng thái ẩn/hiện, cổng bận |
| `tools/verify/CheckAlbum.gd` | golden | Nối vào `VerifyGame` domain `golden` (ADR-09) |

**Cổng CI:** `min_tests.txt` đang là `1114`; sau khi thêm 7 suite phải cập nhật **cùng PR** bằng số thật của `TESTS PASSED: <n> run`. Không đoán số — chạy rồi ghi.

### 5.3 Test cũ phải xanh (không được nới)

| File | Vì sao chạm |
|---|---|
| `tests/test_fishing_rules.gd:31-58` | Chốt cứng tập loài ở `pond`/`falls` → 3 loài mới **chỉ được ở `canal`** |
| `tests/core/test_chest_actions.gd` | `test_loot_uses_the_chest_tier`, `test_toast_names` — thêm 2 dòng loot không được đổi tier hay toast |
| `tests/core/test_data_store.gd:30` | `test_no_data_problems` sẽ tự bắt `album.json` sai |
| `tests/core/test_service_guards.gd:79` | `test_add_and_set_allowed_prefixes` — thêm `profile/album/`, `profile/diary`, `profile/diary_day` vào `LocalService.WRITABLE` (`game/core/LocalService.gd:15`) |
| `tests/test_story_runner.gd` | Không đổi luồng story; hook chỉ đọc kết quả ở `:276` |

---

## 6. Rủi ro & giả định

| # | Rủi ro | Mức | Xử lý |
|---|---|---|---|
| R1 | `service.request()` đồng bộ hôm nay, `NetService` sẽ async → 10 hook gọi trong hàm `void` sẽ vỡ khi đổi | Cao | Gom vào `AlbumHooks.note()` (2.3); khi có NetService chỉ sửa 1 hàm + 10 chỗ thêm `await` |
| R2 | Bướm bay cả đêm (vòng lặp `SceneRebuilder.gd:3614` không gate `night`) | Thấp | Đặc tả dùng đúng thực tế làm `buom_dem`; nếu sau này gate đêm, `buom_dem` vẫn mở được bằng đom đóm? **Không** — phải sửa luật. Ghi chú cho @Architect |
| R3 | Hook (8) đặt trong `_on_events` thấy **mọi** event `grant` của mọi hệ thống, kể cả `xu`/`xp`/`stamp` | Trung bình | Chỉ gọi khi `str(e.get("kind","")) in ["item","material","page"]` **và** `AlbumRules.has("vat_pham_hang", id)`; id lạ thì bỏ im lặng |
| R4 | Ảnh 160×120 cho 40 mục chưa có | Trung bình | `tools/CaptureAlbum.gd` chụp model thật (khuôn `CaptureEffects.gd`); thiếu ảnh thì `art: ""` và UI vẽ khung giấy — không chặn AC-06.3 |
| R5 | `diary_note` gọi ở 9 nơi, dễ quên 1 nơi → ngày đó mất dòng | Trung bình | `test_album_hooks.gd` + `test_diary.gd` phủ đủ 9 nguồn; thiếu hook là đỏ |
| R6 | Thêm 3 loài cá đổi cân bằng câu cá | Thấp | 3 loài chỉ ở kênh, giá 12–16 xu, weight ≤ 0,4 kg; không đụng tỉ lệ loài cũ |
| G1 | Giả định: người chơi chơi 1 mùa 35 ngày, không sang mùa khác trong R1 | — | Tem mùa dời R3 là chấp nhận được |
| G2 | Giả định: `day` trong album là `core_day_index()` (mốc 6:00), không phải `real_day_index()` | — | Khớp `game/life/GameClock.gd:65` và cách `SaveGame` đang lưu |
| G3 | Giả định: "tối thiểu 8 mục/tab" áp cho 5 tab sưu tập; tab Nhật ký tính theo số mẫu câu (9) | — | Nếu áp cả Nhật ký thì 9 ≥ 8 vẫn đạt |

---

## 7. Bàn giao

| Việc | Người nhận | Đầu vào |
|---|---|---|
| `AlbumRules`, `AlbumActions`, `AlbumHooks`, `DiaryRules` + 6 suite test | **@Architect** (chốt API) → @SWE-Builder | Mục 1, 2, 3, 5 |
| `AlbumPanel` 6 tab, trạng thái ẩn/hiện, cổng bận, copy tab Tem mới | **@UI-Designer** | Mục 1.3–1.7, 4.4, 5.1 (AC-06.1/06.2/06.3/06.6) |
| `album.json` 40 mục + `diary.json` 9 mẫu + 2 dòng loot + 3 loài cá | @SWE-Builder | Mục 1, 3.2, 1.10 |

Đặc tả này **không** sửa code, không sửa `PRD.md`/`UI-ALBUM.md`/`TECH-PLAN.md`. Các delta ở 0.1 cần chủ sở hữu tài liệu duyệt trước khi merge.
