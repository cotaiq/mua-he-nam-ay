# PRD — Mùa Hè Năm Ấy — Giai đoạn tiếp theo

| | |
|---|---|
| **Dự án** | Mùa Hè Năm Ấy — game 3D thế giới mở, làng quê Việt thập niên 90 |
| **Nền tảng** | Godot 4.7.2 + GDScript, `D:\game` |
| **Phiên bản PRD** | v1.0 |
| **Ngày** | 2026-11-14 |
| **Tác giả** | @ProductSpec (Product Manager / BA) |
| **Trạng thái** | **Chờ duyệt phạm vi** — chưa chuyển sang thiết kế kỹ thuật |
| **Tài liệu nguồn** | `README.md`, `CLAUDE.md`, `docs/superpowers/specs/*`, `docs/superpowers/plans/*` |

> Mọi con số trong tài liệu này được **đếm trực tiếp từ file** ngày 2026-11-14, không lấy từ README hay từ trí nhớ. Chỗ nào là giả định đều ghi rõ **[giả định]**.

---

## 0. Tóm tắt cho người đọc bận

Game đã có **nội dung rất lớn** — 283.161 dòng GDScript, 1.114 unit test đang pass, một thế giới 4×4 km, 3 truyền thuyết chương 1, hang bí mật, bắn cung, súng sơn, kinh tế, nhiệm vụ, kể chuyện.

Nhưng **chưa có một dòng source nào nằm trong git**: repo chỉ track 15 file (README, LICENSE, .gitignore, .gitattributes, 10 ảnh, 1 video). Toàn bộ `game/`, `tests/`, `tools/`, `assets/`, `SceneRebuilder.gd`, `project.godot` đang untracked. Một lần hỏng ổ đĩa là mất toàn bộ.

Vì vậy đề xuất của tôi cho giai đoạn tới **không phải** thêm tính năng lớn, mà là:

1. **Đóng gói & Ổn định** (git baseline + CI + tách file 4.967 dòng + dọn rác + sửa tài liệu lệch) — khoảng 60% công sức;
2. **Album & Nhật ký** — một tính năng rẻ, người chơi thấy ngay, dùng lại state sẵn có — khoảng 40%.

Sau khi có lưới an toàn, các giai đoạn nội dung (Căn cứ → Hang tầng 2–3 → Phương tiện) mới nên chạy. Chi tiết 5 phương án và xếp hạng ở §3. Ba câu hỏi cần chốt ở §9, mỗi câu đã có mặc định để chỉ cần nói "OK".

---

## 1. Bối cảnh & hiện trạng

### 1.1 Số liệu đo được (2026-11-14)

| Hạng mục | Giá trị đo | Ghi chú |
|---|---|---|
| File `.gd` (trừ `.godot/`, `artifacts/`, `graphify-out/`) | **811** | `game/` 263, `tools/` 124, `tests/` 132, còn lại ở root + `ui/` |
| Tổng dòng GDScript | **283.161** | `Get-Content \| Measure-Object -Line` trên 811 file |
| File test | **132** | `tests/`, `tests/core/`, `tests/cave2/` |
| Hàm `func test_` khai báo | **1.114** | khớp đúng số test chạy được |
| **Test chạy thật hôm nay** | **1114 run, 0 failed** | `godot --headless --path D:\game --script res://tests/run_tests.gd` |
| Exit code của test runner | **1** (dù in `TESTS PASSED`) | do leak RID/ObjectDB lúc thoát — xem R6 |
| Dung lượng `assets/` | **2.042,7 MB** / 3.626 file | |
| Dung lượng `artifacts/` | **1.845,6 MB** | đã gitignore |
| Dung lượng `android/build/` | **8.512 MB** / 46.512 file | **chưa** gitignore — xem R2 |
| Dung lượng `.superpowers/` | **10,8 MB** / 635 file | đã gitignore; chứa **11 bản sao** `SceneRebuilder.gd` |
| Dung lượng `.git/` | **783 MB** (pack 748,75 MB, 1.399 object thừa) | lịch sử cũ còn sót sau reset |
| File được git track | **15** | trên 811 file `.gd` + 3.626 asset |
| Commit | **2** (`a162cf9`, `b33ae6b`), nhánh `main` | remote `github.com/1bilstar/mua-he-nam-ay` |
| Mục chưa commit | **55** | `git status --short` |
| Dữ liệu nội dung | 18 JSON ở `assets/data/` + 4 `quests/` + 4 `stories/` | |
| Mini-game đã làm | **4 / 13** trong spec | `KhoaSo`, `CanhNhip`, `ChuongDa`, `NoiOng` |
| Save version | **4** | `game/SaveGame.gd: const VERSION := 4` |
| TODO/FIXME/HACK trong code | **0** | grep thật; các hit là biến `todo`, `shackle` |

**File lớn nhất (nợ kỹ thuật):**

| File | Dòng | KB |
|---|---|---|
| `SceneRebuilder.gd` | 4.967 | 216,0 |
| `GameHUD.gd` | 843 | 37,6 |
| `VerifyGame.gd` | 783 | 40,4 |
| `game/PlayerController.gd` | 445 | 20,4 |

### 1.2 Đã có — đối chiếu 5 trụ cột trong spec

| Trụ cột (`gameplay-design.md` §1) | Trạng thái | Bằng chứng |
|---|---|---|
| **1. Khám phá có thưởng** | ✅ Xong | Thế giới 4×4 km stream, thành phố >5.000 toà nhà, 5 đỉnh, 2 hang, biển FFT, 3 rương kho báu, `game/world/`, `game/mountain/` |
| **2. Giải đố thay cho cày** | 🟡 Một phần | `game/core/PuzzleRules.gd` + `game/puzzle/` (4 loại), 5 hòm khoá ở `game/cave2/CaveChests.gd`; **thiếu 9 loại** |
| **3. Chiêu thức mạnh, vui, không máu** | ✅ Xong | `game/PlayerSkills.gd` (36,8 KB), `game/Combat.gd`, `SubdueRules`, công an Minsk, `Finisher`, chữ tượng thanh |
| **4. Sống cùng làng** | ✅ Xong | `game/life/npc/` (lịch sinh hoạt, Affinity, Witness), trường 3A, chợ, sân bóng 12 đứa trẻ, nghề bảng tin |
| **5. Không bao giờ hết game** | 🟡 Một phần | `SeasonRules` + `seasons.json` + `DailyRules` chạy; **thiếu** lễ hội cuối mùa, album, căn cứ (3 mục tiêu dài hạn) |

**Hệ thống lõi đã hoàn chỉnh:** GameService/State/Rules thuần (`game/core/` 26 file), save v4 có migration, kinh tế (loot/giá/trần ngày/bảo hiểm hòm), nhiệm vụ (9 loại bước, bảng tin 3 việc/ngày, nhập môn nm_1→nm_4, 5 trạm), kể chuyện (3 truyền thuyết chương 1 + StoryRunner + Dialogue + Cutscene + Storybook), bắn cung v2 (4 thử thách + cung sừng), súng sơn (navmesh riêng + bot AI), nước thực (flow map + FFT + surf), HUD theo ảnh tham chiếu, AutoQuality, Android export.

### 1.3 Còn dở / còn treo

| # | Hạng mục | Trạng thái thật | Nguồn |
|---|---|---|---|
| 1 | Hang Bí Mật tầng 2–3 | Chỉ có tầng 1 (`assets/data/cave_rooms.json` 2,7 KB) | spec §6, dự án con 8 |
| 2 | 9 mini-game còn lại (ghép tranh, mê cung bi, cân đĩa, gương, Hà Nội, ô ăn quan, Sokoban, câu đố dân gian, hòm huyền thoại) | Chưa có | spec §6 bảng |
| 3 | Căn cứ bí mật 5 cấp | **Không có code** (0 hit `can_cu`) | spec §9, dự án con 9 |
| 4 | Phương tiện: diều lượn, thuyền thúng, Cân đẩu vân, cổng dịch chuyển | **Không có code** (0 hit) | spec §5, dự án con 7 |
| 5 | Lễ hội cuối mùa (tuần 29–35) | **Không có** (0 hit `le_hoi`) | spec §3, §9 |
| 6 | Album + nhật ký tự động + tổng kết mùa | Chỉ có Sổ tay nhiệm vụ (`JournalPanel.gd`) | spec §9, dự án con 12 |
| 7 | Truyền thuyết chương sau (Cây đa, Hang sau thác) | Chưa có | spec §8, dự án con 10 |
| 8 | Plan 6 (kể chuyện) | **Nội dung đã có** (3 story JSON + StoryRunner) nhưng file plan đánh dấu **0/16 checkbox** | `plan6-story.md` |

### 1.4 Nợ kỹ thuật & rủi ro

| Mã | Rủi ro | Mức | Bằng chứng |
|---|---|---|---|
| **R1** | **Source không nằm trong git** — mất ổ là mất tất cả | 🔴 Nghiêm trọng | 15 file tracked / 811 file `.gd` |
| **R2** | `android/build/` 8,5 GB chưa gitignore — một `git add .` sẽ nuốt 46.512 file rác vào lịch sử | 🔴 Nghiêm trọng | `.gitignore` không có `android/` |
| **R3** | `assets/` 2 GB: GitHub chặn file >100 MB, repo >1 GB sẽ bị cảnh báo. Chưa có LFS | 🔴 Cao | `.gitattributes` không khai báo LFS |
| **R4** | `SceneRebuilder.gd` 4.967 dòng gánh: dựng cảnh, vòng lặp game, camera, input, service wiring, quick travel, ngày mới | 🟠 Cao | 216 KB; CLAUDE.md tự ghi "refactoring fragile code (the player controller in SceneRebuilder)" |
| **R5** | Không có CI: 1.114 test chỉ chạy khi ai đó nhớ chạy tay | 🟠 Cao | không có `.github/` |
| **R6** | Test runner trả **exit code 1** dù pass → CI ngây thơ sẽ đỏ mãi | 🟠 Trung bình | đo hôm nay: `TESTS PASSED: 1114 run, 0 failed`, exit 1 |
| **R7** | `.superpowers/sdd/base/` giữ 11 bản `SceneRebuilder.gd` + 4 bản `VerifyGame.gd` cũ → sửa nhầm bản là mất code | 🟡 Trung bình | 635 file / 10,8 MB |
| **R8** | `.git` 783 MB với 1.399 object không còn tham chiếu (tàn dư lịch sử cũ) | 🟡 Trung bình | `git count-objects -vH` |
| **R9** | Tài liệu lệch thực tế (xem §1.5) → agent/người mới làm sai quy trình | 🟡 Trung bình | 5 điểm |
| **R10** | File rác `nul` (0 byte) ở root — vá lỗi Windows, không phải mã | 🟢 Thấp | `D:\game\nul` |

### 1.5 Tài liệu lệch thực tế (doc drift) — cần sửa

| # | Tài liệu | Câu sai | Thực tế |
|---|---|---|---|
| D1 | `CLAUDE.md` dòng 52 | "`D:\game` **is not** a git repo, so there's no commit step." | Là git repo, nhánh `main`, 2 commit, remote GitHub |
| D2 | `CLAUDE.md` dòng 31 (gián tiếp) + plan files | "Không phải git repo: **không commit**" | Như trên — quy ước này đang chặn việc tạo baseline |
| D3 | `README.md` badge + §Kiểm thử | "954 bài kiểm thử" | **1.114** test |
| D4 | `README.md` §Chạy game | "Chất lượng đồ hoạ đổi trong menu Cài đặt (Thấp, Trung bình, Cao, Siêu thực)" | Từ 2026-10-16 **không còn menu chất lượng**; `AutoQuality` tự chỉnh |
| D5 | `plan6-story.md` | 0/16 checkbox | Nội dung đã ship (3 story + runner) — plan chưa được tick |

---

## 2. Vấn đề & người dùng mục tiêu

### 2.1 Vấn đề

**Vấn đề 1 — với người chơi:** game đã có rất nhiều *hoạt động* nhưng chưa có *kết quả được ghi nhận*. Người chơi câu được con cá hiếm, gặp con nai đầu tiên, mở hòm Quý — rồi không có chỗ nào để thấy lại. Spec gọi đây là trụ cột 5 ("không bao giờ hết game") và dự án con 12 (Album + nhật ký) nhưng chưa làm. Hệ quả: động lực quay lại hằng ngày yếu, dù nội dung đã đủ.

**Vấn đề 2 — với đội làm game (người dùng nội bộ):** không có lưới an toàn. 283k dòng code không nằm trong version control, 1.114 test không chạy tự động, một file 4.967 dòng là điểm nghẽn cho mọi thay đổi. Mỗi tính năng mới trong hoàn cảnh này đều đắt hơn mức cần thiết và có xác suất mất mát không thể phục hồi.

### 2.2 Người dùng mục tiêu

| Persona | Mô tả | Nhu cầu chính |
|---|---|---|
| **P1 — Người chơi hoài niệm / phụ huynh** | 25–45 tuổi, chơi buổi tối 30–60 phút, thích không khí làng quê 90 | Thấy tiến bộ của mình, có lý do mở game lại |
| **P2 — Người chơi nhỏ tuổi** | 8–12 tuổi, chơi trên PC/Android | Bộ sưu tập dễ hiểu, phần thưởng nhìn thấy được |
| **P3 — Dev/agent làm game** (nội bộ) | Làm tính năng theo plan, thường là agent tự động | Build xanh, test nhanh, file vừa phải, tài liệu đúng |

> P3 là người dùng thật của giai đoạn này: họ là người hưởng lợi trực tiếp từ CI, git baseline và việc tách file.

### 2.3 Tiêu chí thành công của giai đoạn

| # | Tiêu chí | Cách đo |
|---|---|---|
| S1 | Không thể mất source do sự cố máy | `git clone` từ remote trên máy khác dựng lại được project và chạy 1.114 test |
| S2 | Mọi thay đổi đều được kiểm tra tự động | Một PR cố tình làm hỏng 1 test → CI đỏ trong < 10 phút |
| S3 | Không file nào quá lớn để sửa an toàn | Không file `.gd` nào > 1.500 dòng trong `game/` |
| S4 | Người chơi thấy được tiến bộ của mình | Album mở được, hiển thị đúng số mục đã gặp; nhật ký có ≥ 1 dòng sau một ngày chơi |
| S5 | Không hồi quy | 1.114 test vẫn pass, `ParseCheck` 0 `SCRIPT ERROR` |

---

## 3. Năm phương án phạm vi

| Mã | Phương án | Mục tiêu | Giá trị cho người chơi | Phức tạp | Rủi ro |
|---|---|---|---|---|---|
| **A** | **Đóng gói & Ổn định** | git baseline, CI, tách `SceneRebuilder.gd`, dọn rác, sửa doc | ⭐ (gián tiếp: ít bug hơn, ra bản nhanh hơn) | **M** | Thấp–TB: tách file sai thứ tự gây hồi quy |
| **B** | **Album & Nhật ký** | bộ sưu tập (cá, hoa, côn trùng, vật phẩm hang, tem), nhật ký tự động mỗi ngày, trang tổng kết mùa | ⭐⭐⭐⭐ (thấy tiến bộ, lý do quay lại) | **S–M** | Thấp: chủ yếu thêm mới, đụng save v5 |
| **C** | **Căn cứ bí mật** | chòi 5 cấp, xưởng chế, tủ trưng bày, giường nghỉ, bạn ghé chơi | ⭐⭐⭐⭐⭐ (mục tiêu dài hạn, tiêu xu/vật liệu) | **M–L** | TB: cân bằng kinh tế, thêm nguồn thu mới |
| **D** | **Hang tầng 2–3 + 9 mini-game** | mở rộng hang, thêm 9 loại đố | ⭐⭐⭐⭐ (trụ cột "giải đố thay vì cày") | **L** | Cao: khối lượng nội dung lớn, pipeline bake hang, gánh test |
| **E** | **Phương tiện & di chuyển** | diều lượn, thuyền thúng, Cân đẩu vân (bay), cổng dịch chuyển | ⭐⭐⭐⭐⭐ (cảm giác tự do, mở chiều dọc) | **L** | Cao: vật lý bay/thuyền đụng `PlayerController` + camera — vùng dễ vỡ nhất |

### 3.1 Xếp hạng

| Hạng | Phương án | Lý do |
|---|---|---|
| 1 | **A** | Là điều kiện tiên quyết của mọi thứ khác. Chi phí thấp, xoá rủi ro không thể phục hồi (R1–R3). Không làm bây giờ thì mọi phương án sau đều đứng trên nền không an toàn. |
| 2 | **B** | Tỉ lệ giá-trị/công sức tốt nhất trong 4 phương án nội dung. Tái dùng `profile/unlocks`, `records`, `materials`, quest state — gần như không thêm hệ thống mới. Là "quả chín" để có kết quả nhìn thấy ngay sau giai đoạn nền. |
| 3 | **C** | Mục tiêu dài hạn mạnh nhất còn thiếu, và spec đã có sẵn bảng giá (200/600/1.500/3.500/8.000 xu) nên ít mơ hồ. Nhưng cần B xong (album/tủ trưng bày là một phần của căn cứ) và cần nền kinh tế ổn định. |
| 4 | **D** | Giá trị cao nhưng đắt nhất và phụ thuộc pipeline bake hang. Nên làm khi đã có CI để bắt hồi quy. |
| 5 | **E** | Rủi ro kỹ thuật cao nhất (đụng player controller + camera + physics). Nên làm sau khi `SceneRebuilder.gd` đã được tách — nếu không, mọi thay đổi chuyển động đều rơi vào file 4.967 dòng. |

### 3.2 Đề xuất mặc định

> **Giai đoạn tới = A (60% công sức) + B (40% công sức), khoảng 3 tuần.**

Lý do: A là điều kiện sống còn và rẻ; B là tính năng duy nhất trong 4 phương án nội dung mà (a) không cần hệ thống mới, (b) không đụng file dễ vỡ, (c) cho người chơi một lý do quay lại *ngay trong giai đoạn này*. Làm A rồi B cũng tạo đúng thứ tự phụ thuộc cho C: tủ trưng bày của căn cứ chính là Album nhìn từ trong game.

**Nếu người dùng muốn một tính năng "to" thay vì nền tảng:** chọn **C (Căn cứ)**, và vẫn phải làm A.1 (git baseline) trong 1 ngày trước khi bắt đầu — đó là điều kiện không thương lượng.

---

## 4. Phạm vi IN / OUT (phương án mặc định A + B)

### 4.1 IN — Workstream 1: Đóng gói & Ổn định

| Mã | Việc | Ghi chú |
|---|---|---|
| W1.1 | **Git baseline**: commit toàn bộ source (`.gd`, `.tscn`, `project.godot`, `shaders/`, `tests/`, `tools/`, `ui/`, `assets/data/`, `assets/places.json`, `assets/world/*.json`), bổ sung `.gitignore` cho `android/`, `.superpowers/`, `nul` | Không đưa `assets/` 2 GB vào lịch sử thường |
| W1.2 | **Chiến lược asset**: chọn LFS hoặc phát hành asset pack riêng (xem câu hỏi Q2) | Chặn cứng ở 100 MB/file của GitHub |
| W1.3 | **CI**: workflow chạy `ParseCheck` (grep `SCRIPT ERROR`/`Parse Error`) + `run_tests.gd`, parse stdout chứ không tin exit code | Bắt buộc vì R6 |
| W1.4 | **Tách `SceneRebuilder.gd`** theo ranh giới đã có sẵn trong code (camera / quick travel / service wiring / new-day / dựng cảnh) — **chỉ di chuyển code, không đổi hành vi** | Từng bước, mỗi bước test xanh |
| W1.5 | **Dọn rác & sửa doc**: xoá `.superpowers/sdd/base` cũ, `git gc`, sửa D1–D5 | |
| W1.6 | **README/CLAUDE.md** khớp thực tế: 1.114 test, không còn menu chất lượng, có git | |

### 4.2 IN — Workstream 2: Album & Nhật ký

| Mã | Việc | Ghi chú |
|---|---|---|
| W2.1 | `assets/data/album.json`: danh mục 5 nhóm (cá, hoa/cây, côn trùng, vật phẩm hang, tem mùa), mỗi mục có `id`, `name`, `kind`, `hint_place`, `tier` | Nội dung là dữ liệu, không hardcode |
| W2.2 | Rules thuần `game/core/AlbumRules.gd`: `entry_for(kind, id)`, `seen(state, kind, id)`, `completion(state)` | Không đụng scene, test headless được |
| W2.3 | Handler `album_see` trong `game/core/actions/` — mọi lần "gặp lần đầu" đi qua `service.request()` | Đúng hợp đồng `game/core/CONTRACTS.md` |
| W2.4 | Panel `game/ui/AlbumPanel.gd`: 5 tab, ô đã gặp hiện ảnh + tên, ô chưa gặp là bóng mờ + gợi ý vùng; mở từ Sổ tay | Tái dùng `Glass.gd`, `RpgMenuFrame` |
| W2.5 | Nhật ký: mỗi `new_day` ghi **tối đa 1 dòng** tóm tắt từ events của ngày hôm trước (bỏ qua nếu ngày đó không có gì đáng kể) | Tránh spam |
| W2.6 | Trang tổng kết mùa: sinh khi `SeasonRules` chuyển mùa — số nhiệm vụ xong, xu kiếm, mục album mới | |
| W2.7 | Save **v5** + migration từ v4 (thêm `profile/album`, `profile/diary`) | `SaveGame.VERSION` 4 → 5 |
| W2.8 | Hook "gặp lần đầu" vào 5 nguồn: câu cá, hái hoa/thảo dược, bắt côn trùng, mở hòm hang, nhận tem | Mỗi hook 1 dòng gọi service |

### 4.3 OUT — không làm trong giai đoạn này

- ❌ Căn cứ bí mật (C), hang tầng 2–3 (D), phương tiện (E), lễ hội cuối mùa, truyền thuyết chương sau
- ❌ 9 mini-game còn lại
- ❌ Chơi mạng / tài khoản / NetService (spec đã hoãn)
- ❌ Thay đổi cân bằng kinh tế, giá, loot table
- ❌ Đổi pipeline bake thế giới (`gen_world.py`, `gen_transit.py`) — tránh rebake 8 phút + 20 phút map
- ❌ Đụng `artifacts/`, `assets/` nặng, `video/`
- ❌ Viết lại `GameHUD.gd` (chỉ thêm nút mở Album)
- ❌ Bất kỳ thay đổi nào làm đỏ 1 trong 1.114 test hiện có

---

## 5. User stories & Acceptance Criteria

> Quy ước: mỗi AC phải **kiểm chứng được bằng lệnh hoặc bằng quan sát cụ thể**, không dùng "hoạt động đúng".

### Workstream 1 — Đóng gói & Ổn định

#### US-01 — Baseline git (P3, Must)
*Là một dev, tôi muốn toàn bộ source nằm trong git để một sự cố máy không xoá mất 283k dòng.*

**AC-01.1** Sau khi commit, `git ls-files` trả **≥ 700** file, trong đó có `project.godot`, `SceneRebuilder.gd`, `game/`, `tests/run_tests.gd`, `shaders/`, `tools/`.
**AC-01.2** `git status --porcelain` trả **rỗng** (không còn mục untracked ngoài thứ đã gitignore).
**AC-01.3** `git ls-files android` và `git ls-files .superpowers` trả **rỗng**.
**AC-01.4** `git ls-files | ForEach-Object { (Get-Item $_).Length } | Measure-Object -Maximum` ≤ **100 MB** (giới hạn cứng của GitHub), hoặc file lớn đã nằm trong LFS.
**AC-01.5** Clone repo ra thư mục khác, chép `assets/` từ bản phát hành, chạy `godot --headless --import` rồi `run_tests.gd` → in `TESTS PASSED: 1114 run, 0 failed`.

#### US-02 — CI bắt hồi quy (P3, Must)
*Là một dev, tôi muốn mỗi push được kiểm tra tự động để không ai merge code làm hỏng 1.114 test.*

**AC-02.1** Workflow chạy trên mỗi push và mỗi PR; thời gian < **10 phút**.
**AC-02.2** Job **đỏ** khi output `ParseCheck` chứa `SCRIPT ERROR` hoặc `Parse Error` (kể cả khi `failures: 0`).
**AC-02.3** Job **đỏ** khi output test không chứa dòng `TESTS PASSED:` hoặc chứa `failed` khác `0 failed`.
**AC-02.4** Job **xanh** trên commit baseline dù process trả exit code 1 — chứng minh CI đọc stdout chứ không tin exit code.
**AC-02.5** Có 1 commit thử cố tình sửa sai 1 assert → CI đỏ; revert → CI xanh. (Kiểm chứng bằng 2 lần chạy thật, không phải suy luận.)

#### US-03 — Tách `SceneRebuilder.gd` không đổi hành vi (P3, Should)
*Là một dev, tôi muốn file dựng cảnh không còn 4.967 dòng để sửa camera hay quick travel mà không sợ.*

**AC-03.1** Sau khi tách, **không file `.gd` nào trong `game/` vượt 1.500 dòng**.
**AC-03.2** `ParseCheck` in `failures: 0` **và** grep không có `SCRIPT ERROR`.
**AC-03.3** `run_tests.gd` vẫn `TESTS PASSED: 1114 run, 0 failed`.
**AC-03.4** `VerifyGame.gd -- --fresh` chạy hết, không có domain check mới đỏ (so với log trước khi tách).
**AC-03.5** Mỗi bước tách là **một commit riêng**, chỉ di chuyển code — diff không chứa thay đổi logic (không đổi biểu thức, không đổi thứ tự gọi).

#### US-04 — Tài liệu khớp thực tế (P3, Must)
**AC-04.1** `CLAUDE.md` không còn câu `"D:\game is not a git repo"`.
**AC-04.2** `README.md` ghi **1.114** test, không còn **954**.
**AC-04.3** `README.md` không còn câu "Chất lượng đồ hoạ đổi trong menu Cài đặt".
**AC-04.4** `plan6-story.md` được tick đúng trạng thái thật (hoặc ghi rõ "đã ship, plan không cập nhật").

### Workstream 2 — Album & Nhật ký

#### US-05 — Xem bộ sưu tập (P2, Must)
*Là một người chơi nhỏ, tôi muốn mở một trang thấy mình đã bắt được những con cá, hái những bông hoa nào, để biết còn thiếu gì.*

**AC-05.1** Từ Sổ tay mở được tab **Bộ sưu tập** bằng phím/chuột, không cần điều kiện tiến trình.
**AC-05.2** Album có đúng **5 tab**: Cá, Hoa & cây, Côn trùng, Vật phẩm hang, Tem. Mỗi tab hiện `đã gặp / tổng` (ví dụ `7/24`).
**AC-05.3** Mục đã gặp: hiện tên + hình. Mục chưa gặp: ô mờ, không lộ tên, có gợi ý vùng (ví dụ "ven suối", "trên núi").
**AC-05.4** Mọi `id` trong `assets/data/album.json` phải tồn tại trong `items.json`/`materials.json`/`loot_tables.json` — kiểm bằng `DataStore.problems()`, trả rỗng.
**AC-05.5** Test `tests/core/test_album_rules.gd`: 1 mục gặp 2 lần chỉ đếm 1; `completion()` đúng ở 0%, 50%, 100%; state hỏng (id lạ) không crash.
**AC-05.6** Mở album khi đang trong hội thoại/câu đố/súng sơn → panel không mở (không chồng UI), có test.

#### US-06 — Ghi nhận "gặp lần đầu" qua service (P2, Must)
*Là người chơi, khi tôi câu được con cá đầu tiên, album tự ghi — tôi không phải bấm gì.*

**AC-06.1** Câu cá lần đầu một loài → state có `profile/album/ca/<id> = {day, place}`; lần 2 không đổi `day`.
**AC-06.2** Hái hoa/thảo dược, bắt côn trùng, mở hòm hang, nhận tem — mỗi nguồn ghi đúng nhóm của nó.
**AC-06.3** Việc ghi đi qua `service.request("album_see", ...)`, **không** ghi trực tiếp `core.data` (kiểm bằng grep: không có `core.data["profile"]["album"]` ngoài handler).
**AC-06.4** Có toast nhẹ khi mục mới được ghi ("Đã ghi vào bộ sưu tập: Cá rô đồng"), và **không** toast khi đã có.
**AC-06.5** `album_see` với `kind`/`id` không tồn tại → `ok: false`, không ghi state, không crash.

#### US-07 — Nhật ký hằng ngày (P1, Should)
*Là người chơi lớn tuổi, tôi muốn mỗi ngày chơi xong có một dòng ghi lại chuyện đã xảy ra, như một cuốn nhật ký.*

**AC-07.1** Sau một ngày chơi có ít nhất 1 sự kiện đáng kể (xong nhiệm vụ, mở hòm, thắng thử thách), lúc 6:00 hôm sau nhật ký có **đúng 1** dòng cho ngày đó.
**AC-07.2** Ngày không có sự kiện nào → **không** có dòng (không ghi "hôm nay không có gì").
**AC-07.3** Nhật ký giữ tối thiểu **30** dòng gần nhất; dòng cũ hơn bị cắt, không làm phình save.
**AC-07.4** Câu chữ nằm trong `assets/data/` (mẫu câu + tham số), không viết trong code.
**AC-07.5** Test: giả lập 3 ngày (có/không/có sự kiện) → đúng 2 dòng, đúng thứ tự, đúng nội dung.

#### US-08 — Save v5 không mất tiến trình (P1, Must)
*Là người chơi đang có save cũ, tôi muốn mở game sau khi cập nhật và vẫn còn nguyên tiến trình.*

**AC-08.1** `SaveGame.VERSION` = 5; load file v4 → migrate, không mất xu/cấp/vật phẩm/nhiệm vụ/truyền thuyết.
**AC-08.2** Save v5 mở lại được bằng chính bản v5 (round-trip: ghi → đọc → so sánh state).
**AC-08.3** File save hỏng/không đọc được → game vẫn vào được bằng save mới, không crash (hành vi hiện có phải giữ).
**AC-08.4** Test `tests/core/test_save_v5.gd` phủ: v4 đầy đủ, v4 thiếu khoá, v5 round-trip, file rác.

---

## 6. Sơ đồ Mermaid

### 6.1 Luồng chính của giai đoạn

```mermaid
flowchart TD
    A["Hiện trạng: 811 file .gd, 1114 test pass<br/>15 file trong git"] --> B{"Duyệt phạm vi?"}
    B -- "Chưa duyệt" --> Z["Dừng: PRD chờ"]
    B -- "Duyệt A + B" --> C["W1.1 Git baseline<br/>commit source + .gitignore"]
    C --> D["W1.3 CI: parse + 1114 test<br/>parse stdout, không tin exit code"]
    D --> E["W1.4 Tách SceneRebuilder.gd<br/>từng bước, test xanh mỗi bước"]
    E --> F["W1.5 Dọn rác + sửa doc drift D1-D5"]
    F --> G["W2.1 album.json + AlbumRules"]
    G --> H["W2.3 handler album_see + hook 5 nguồn"]
    H --> I["W2.4 AlbumPanel + W2.5 nhật ký"]
    I --> J["W2.7 save v5 + migration"]
    J --> K{"S1-S5 đạt?"}
    K -- "Không" --> L["Sửa, chạy lại CI"]
    L --> K
    K -- "Có" --> M["Bàn giao: @UI-Designer polish, @Architect review<br/>→ giai đoạn C (Căn cứ)"]
```

### 6.2 Đường đi của một mục album (bắt buộc qua service)

```mermaid
sequenceDiagram
    participant S as Scene nguồn
    participant UI as Toast và AlbumPanel
    participant SVC as LocalService
    participant R as AlbumRules thuần
    participant ST as CoreState JSON

    S->>SVC: await request("album_see", {kind, id, place})
    SVC->>R: entry_for(kind, id)
    alt id không tồn tại
        R-->>SVC: null
        SVC-->>S: {ok: false, error: "unknown_entry"}
    else đã gặp trước đó
        R-->>SVC: entry
        SVC-->>S: {ok: true, events: []}
    else lần đầu
        R-->>SVC: entry
        SVC->>ST: set_at("profile/album/<kind>/<id>", {day, place})
        SVC-->>S: {ok: true, events: [album_new, toast]}
        S->>UI: hiện toast "Đã ghi vào bộ sưu tập"
    end
```

### 6.3 Vòng đời một mục album

```mermaid
stateDiagram-v2
    [*] --> ChuaGap: album.json có mục
    ChuaGap --> DaGap: album_see lần đầu
    DaGap --> DaGap: album_see lần sau (không đổi day)
    DaGap --> [*]: tổng kết mùa (chỉ đếm, không xoá)
    note right of ChuaGap
        UI: ô mờ + gợi ý vùng
        Không lộ tên
    end note
    note right of DaGap
        UI: hình + tên + ngày gặp
    end note
```

---

## 7. Edge cases

| # | Tình huống | Hành vi mong đợi | Kiểm bằng |
|---|---|---|---|
| E1 | `album_see` với `id` không có trong `album.json` | `ok: false`, không ghi state, không crash | AC-06.5 |
| E2 | Câu cùng một loài cá lần 2 | Không tạo mục mới, không toast, không đổi `day` | AC-05.5, AC-06.4 |
| E3 | Người chơi đổi ngày máy về quá khứ | Nhật ký không ghi trùng ngày; album không mất mục | test ngày âm/giảm |
| E4 | Mở Album khi đang trong câu đố / hội thoại / trận súng sơn | Panel không mở, game không pause chồng | AC-05.6 |
| E5 | Mở Album đúng lúc `new_day` đang chạy (6:00) | Không có 2 lần ghi nhật ký cho 1 ngày | test race: gọi 2 lần liền |
| E6 | Save v4 có `profile` thiếu khoá `album`/`diary` | Migration bù khoá rỗng, không crash | AC-08.1 |
| E7 | Save v5 bị sửa tay, `album` là chuỗi thay vì dict | Load bỏ qua phần hỏng, giữ phần còn lại, log 1 dòng | AC-08.3 |
| E8 | Người chơi xoá save giữa chừng | Vào game mới bình thường, album rỗng, không crash | thủ công |
| E9 | `assets/data/album.json` thiếu file / JSON sai | `DataStore.problems()` báo lỗi; game vẫn chạy, album tab rỗng | test DataStore |
| E10 | Mục album trỏ tới item đã bị xoá khỏi `items.json` | `problems()` báo; UI hiện ô "không rõ", không crash | AC-05.4 |
| E11 | Tổng kết mùa khi người chơi chưa gặp mục nào | Trang tổng kết vẫn mở, hiện 0, không chia cho 0 | test `completion()` = 0 |
| E12 | CI chạy trên máy không có GPU | Chỉ chạy `--headless`; không gọi `VerifyGame`/capture | AC-02.1 |
| E13 | `git add .` vô tình nuốt `android/build` 8,5 GB | `.gitignore` chặn trước; CI có bước kiểm `git ls-files android` rỗng | AC-01.3 |
| E14 | Tách `SceneRebuilder.gd` làm mất thứ tự khởi tạo (service trước, scene sau) | Test + VerifyGame bắt; nếu đỏ thì revert bước đó, không sửa tiếp | AC-03.3, AC-03.4 |
| E15 | Hai agent cùng sửa `SceneRebuilder.gd` | Chỉ 1 làn sở hữu file tại một thời điểm (quy ước đã có trong plan) | review PR |

---

## 8. Rủi ro & giả định

### 8.1 Rủi ro của giai đoạn

| Mã | Rủi ro | Xác suất | Tác động | Giảm thiểu |
|---|---|---|---|---|
| G1 | Tách `SceneRebuilder.gd` gây hồi quy khó tìm | TB | Cao | Tách từng bước, 1 commit/bước, test + VerifyGame mỗi bước; bước nào đỏ thì revert |
| G2 | Asset 2 GB không đưa lên git được → clone mới không chạy | Cao | TB | Chọn LFS hoặc asset pack riêng (Q2); CI chỉ cần source + `assets/data` |
| G3 | CI đỏ vì exit code 1 (R6) | Chắc chắn | TB | Parse stdout (AC-02.3/02.4) |
| G4 | Album thành "danh sách chết" — người chơi không quan tâm | TB | TB | Gắn phần thưởng nhỏ khi hoàn thành bộ (spec §4 đã có "hoàn thành bộ sưu tập được thưởng lớn") |
| G5 | Save v5 làm hỏng save của người chơi thật | Thấp | Rất cao | Migration có test v4 đầy đủ/thiếu khoá/rác; giữ bản backup `.bak` trước khi ghi |
| G6 | Phình phạm vi: Album kéo theo trang trí, tủ trưng bày, căn cứ | Cao | TB | OUT ở §4.3 là chốt; mọi thêm mới phải qua duyệt lại PRD |

### 8.2 Giả định (cần kiểm chứng)

| # | Giả định | Cần kiểm chứng bởi |
|---|---|---|
| A1 | Người chơi thật sự muốn một bộ sưu tập | **[giả định]** — chưa có dữ liệu người chơi; nên thử với 3–5 người trước khi đầu tư màn hình lớn |
| A2 | `assets/` có thể tách khỏi repo mà vẫn dựng lại được | kiểm bằng clone khô |
| A3 | Tách `SceneRebuilder.gd` không cần đổi API nội bộ | đọc kỹ trước khi bắt đầu; nếu phải đổi API thì chia nhỏ hơn nữa |
| A4 | 1.114 test là baseline đúng, không có test bị skip ngầm | runner in `1114 run, 0 failed`; cần xác nhận không có `--only` mặc định |
| A5 | Album 5 nhóm là đủ cho mùa 1 | spec §9 liệt kê 5 nhóm; có thể thiếu "ảnh chụp" — chưa làm chế độ chụp ảnh |

---

## 9. Câu hỏi cần người dùng chốt

> Chỉ 3 câu. Mỗi câu có **đề xuất mặc định** — nếu đồng ý cả ba, chỉ cần trả lời "OK".

### Q1 — Phạm vi giai đoạn này?

**Đề xuất mặc định:** **A + B** — "Đóng gói & Ổn định" (git baseline, CI, tách `SceneRebuilder.gd`, dọn rác, sửa doc) cộng "Album & Nhật ký", khoảng 3 tuần.

Lý do: source hiện không nằm trong git (rủi ro mất không phục hồi được), và Album là tính năng rẻ nhất trong 4 phương án nội dung mà vẫn cho người chơi kết quả thấy được.

Các lựa chọn khác: **C** Căn cứ bí mật · **D** Hang tầng 2–3 + 9 mini-game · **E** Phương tiện & di chuyển.

### Q2 — Đưa asset 2 GB lên repo thế nào?

**Đề xuất mặc định:** **Source + dữ liệu lên GitHub, asset nặng phát hành riêng.**
- Vào git: `.gd`, `.tscn`, `project.godot`, `shaders/`, `tests/`, `tools/`, `ui/`, `assets/data/`, `assets/places.json`, `assets/world/*.json`, `export_presets.cfg`.
- Không vào git: `assets/` 2 GB (model, texture, audio), `android/build` 8,5 GB, `artifacts/`, `video/`.
- Asset đóng gói thành `assets-pack-v1.zip` đính kèm GitHub Release, có script `tools/fetch_assets.ps1` tải và giải nén.

Lý do: GitHub chặn file > 100 MB và phàn nàn repo > 1 GB; LFS miễn phí chỉ 1 GB storage/tháng nên 2 GB asset sẽ tốn phí và vẫn chậm. Cách này giữ repo nhẹ (~30–50 MB) và CI chạy nhanh.

Phương án khác: **Git LFS toàn bộ `assets/`** (đơn giản hơn cho dev, tốn phí) · **Đưa tất cả lên, chấp nhận repo nặng** (không khuyến nghị).

### Q3 — Mức kiểm soát chất lượng bắt buộc trước khi merge?

**Đề xuất mặc định:** **CI bắt buộc parse + toàn bộ 1.114 test; `VerifyGame` chạy tay cuối mỗi workstream.**
- Mỗi PR: `ParseCheck` 0 `SCRIPT ERROR` **và** `TESTS PASSED: <n> run, 0 failed`, với `n` không giảm.
- Test mới bắt buộc cho: mọi action mới (`album_see`), migration save, `AlbumRules`.
- `VerifyGame` (25 phút, cần GPU) **không** đưa vào CI — chạy tay trước khi kết thúc giai đoạn, log lưu vào `artifacts/`.

Lý do: CI headless chạy được ở mọi nơi; `VerifyGame` cần cửa sổ GPU nên sẽ làm CI chậm và dễ flaky.

Phương án khác: **thêm `VerifyGame -- --only=<domain>` vào CI** (chậm hơn, cần runner có GPU) · **chỉ parse, test chạy tay** (không khuyến nghị).

---

## 10. Bàn giao

### 10.1 Tài liệu

| Tài liệu | Đường dẫn |
|---|---|
| PRD này | `D:\game\docs\PRD.md` |
| Spec gameplay gốc | `docs/superpowers/specs/2026-09-29-gameplay-design.md` |
| Spec bắn cung + súng sơn | `docs/superpowers/specs/2026-10-18-archery-paintball-design.md` |
| Spec nước thực | `docs/superpowers/specs/2026-10-24-realistic-water-design.md` |
| Bản đồ đợt 1 + trạng thái plan | `docs/superpowers/plans/2026-09-29-wave1-overview.md` |
| Hợp đồng service/state | `game/core/CONTRACTS.md` |

### 10.2 Việc tiếp theo (sau khi người dùng duyệt)

1. **@Architect** — chốt kiến trúc cho W1.4 (ranh giới tách `SceneRebuilder.gd`), W1.3 (hình dạng CI), W2.7 (save v5 + migration), và review rủi ro G1/G5.
2. **@UI-Designer** — luồng màn hình Album (5 tab, ô mờ, gợi ý vùng), vị trí nút mở trong Sổ tay, và cách hiển thị toast "mục mới" không chồng HUD.
3. **Tôi (@ProductSpec)** — cập nhật PRD thành v1.1 khi phạm vi chốt, và viết acceptance test dạng checklist cho từng workstream.

### 10.3 Trạng thái

**DỪNG.** PRD đang ở trạng thái *chờ duyệt phạm vi*. Chưa có thiết kế kỹ thuật, chưa có code, chưa commit, chưa export. Trả lời Q1–Q3 (hoặc "OK" để nhận cả ba mặc định) để mở giai đoạn.
