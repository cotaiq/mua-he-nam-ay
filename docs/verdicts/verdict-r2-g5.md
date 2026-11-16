# Verdict review G5 — bạn bè ghé chơi (R2)

- Người review: @Architect · Ngày: 2026-11-16
- Đối tượng: main `D:\game` @ `ae45528` (merge của `feat/r2-g5` = `55a9c14`, 4 commit `debe057..55a9c14`, 9 file +570/−10), đọc chỉ-đọc (read-only). Clone review `D:\Dev\game-r2-arch` tái tạo từ `D:\game` @ `ae45528` trước khi ghi verdict này (clone cũ đã bị xoá ngoài ý kiến của tôi; các verdict G1/G2/G3+G6 vẫn nguyên trong lịch sử main — commit `7066749`).
- Phương pháp: đọc từng file code/test/data thực tế + đối chiếu `docs/PRD-R2.md` AC-15.1→15.4, `docs/TECH-PLAN-R2.md` §3 dòng G5 (WBS:91). **Tự chạy cổng độc lập trên `D:\game` @ `ae45528`** (không chỉ trích số PM/SWE):
  - Parse: `PARSE CHECK ALL: 299 files scanned, failures: 0`
  - Suite đủ: `TESTS PASSED: 1328 run, 0 failed, 0 skipped in 29s wall (6 shards)`
  - Suite riêng visit: `--only=friends_visit` → `TESTS PASSED: 11 run, 0 failed, 0 skipped`

## Kết luận tổng: ✅ ĐẠT — không rework

| # | Mục | Verdict | Dẫn chứng chính |
|---|---|---|---|
| 1 | `cast.json` lines_visit (AC-15.1 "thoại riêng") | ✅ ĐẠT | 3 bạn × 3 dòng ghé riêng, không rỗng (cast.json:68-72 Tí, 99-103 Hoa, 128-132 Tèo); data-only, không chữ nào hardcode trong code |
| 2 | `Cast.problems()` kiểm lines_visit | ✅ ĐẠT | Thêm vào danh sách kiểm mảng thoại chung (Cast.gd:188) + bắt buộc friend phải có `lines_visit` (Cast.gd:200); test khóa bảng (test:132-139) |
| 3 | Gate cấp ≥ 2 + khung giờ (AC-15.1) | ✅ ĐẠT | `_visit_open()` = `base_level() >= VISIT_LEVEL(2)` và `840 ≤ minute < 1140` = 14:00–19:00 (Friends.gd:75-77, 285-287); `base_level` đọc phòng vệ qua `BaseRules.level_of` (Friends.gd:252-257); test level 0/1 không ghé, không tốn marker (test:156-166) |
| 4 | Deterministic 1 bạn/ngày | ✅ ĐẠT | `visitor_of(day) = IDS[posmod(day, 3)]` (Friends.gd:227-228); `_day_place` chỉ gán "visit" cho đúng visitor của core day (Friends.gd:297-300); test 3 ngày 3 người + vòng lặp quay lại (test:144-151), ngày kế là người khác (test:230-245) |
| 5 | Marker `daily/counters/visit_<id>` qua `DailyRules.try_consume` | ✅ ĐẠT | `used > 0` short-circuit rồi mới `try_consume(daily, core_day, key, 1)` (Friends.gd:272-280); core day qua `clock.core_day_index()` — rolls 6:00 đúng chuẩn (Friends.gd:261-265); đúng "cửa non-service" như chính header DailyRules ghi (DailyRules.gd:7); CONTRACTS.md:31 cùng commit `67a6892`, ghi rõ "no handler, no events" |
| 6 | Về nhà 19:00 (AC-15.4) | ✅ ĐẠT | Cửa đóng → `place_now()` = "house" theo schedule từ 1140 (cast.json:10); test: 19:05 hết ghé + trong nhà + quay ngược đồng hồ cùng ngày **không tốn marker lần 2** (test:209-227) |
| 7 | Greet +Affinity trần 1 lần/ngày (AC-15.2/15.3) | ✅ ĐẠT | `talk()` → `is_visiting` → `aff.greet(id, day)` (Friends.gd:956-960); trần nằm trong chính `Affinity.greet` (Affinity.gd:78-83); test: lần 1 +3 (23), lần 2 không cộng, bạn không ghé thì không greet (test:262-279) |
| 8 | Thoại riêng khi ghé | ✅ ĐẠT | `lines_for`: đang ghé → `Cast.lines(id, "lines_visit")` (Friends.gd:920-921); test: Hoa ở camp nói lines_visit, Tí ở sân nói lines_idle (test:250-259) |
| 9 | E1 — không kẹt hình khối căn cứ | ✅ ĐẠT | `visit_spot() = TreeHouse.SPOT + (3.4, 2.2)` (Friends.gd:81, 233-234); tôi tự đối chiếu hình học `blocks_for(0..5)` + TRUNK_R 0.5: mọi khối cách ≥ mức clearance 0.4m; test khóa 400 tick × 6 cấp (test:189-204); [G] CheckBase kiểm ngoài trunk + khối cấp 3 (CheckBase.gd:60-70) |
| 10 | E19 — không đứng lên người chơi | ✅ ĐẠT | `_visit_point`: điểm trong 1.5m bị đẩy ra phía của bạn, đường đi không cắt qua người nằm ≥ 1.2m, 8 lần thử rồi đứng yên (Friends.gd:315-326); test người nằm ngay điểm ghé: closest ≥ 0.8m, cuối ≥ 1.2m (test:308-322) |
| 11 | Đổi cấp giữa lúc ghé không văng người chơi | ✅ ĐẠT | Visit thuần đọc state mỗi tick, không đụng vị trí player, không audio; test nâng 2→3 giữa ghé: vẫn ghé, đọc đúng cấp mới, player đứng yên, affinity không đổi, FakeAudio rỗng (test:285-305) |
| 12 | CheckBase [G] visitor (AR7) | ✅ ĐẠT | CheckBase.gd:43-82: ghim đồng hồ 15:00 qua `override_unix` (restore pin dòng 82, 84), `step_override` chặn story step giữ bạn (dòng 52, restore 81), kiểm: đúng visitor trong ngày, < 9m, ngoài trunk + khối cấp 3, prompt E chứa tên, E mở dialogue, capture `godot-base-visit.png` |
| 13 | `min_tests` 1317 → 1328 | ✅ ĐẠT | Diff đúng 1 dòng `1317` → `1328` = +11 (`.github/ci/min_tests.txt`), README badge 1.328 cùng commit `58c70ff`; tôi chạy thật được 1328/0 toàn bộ + riêng friends_visit 11/0 |

## Ghi chú cherry-pick (đã biết, không tính là lỗi)

Message commit `58c70ff` còn ghi "min_tests 1288->1299" — số của bản gốc trên base cũ `058d104`; trên base mới `7066749` thật là 1317→1328, cùng delta +11. Nội dung file (`min_tests.txt`, README) khớp đúng 1328. Theo thống nhất với PM: message cherry-pick giữ nguyên, không rework.

## Ghi chú không chặn (không cần rework)

- **N1 — [G] chỉ kiểm khối cấp 3:** CheckBase dựng camp level 3 nên phần [G] mới kiểm hình khối cấp 3; cấp 0–5 đã do suite [T] khóa qua `_inside_camp` (test:118-127, chạy cả 6 cấp). Không cần đổi.
- **N2 — fallback thoạt vô hại:** `lines_for` rơi về `lines_idle` nếu `lines_visit` rỗng (Friends.gd:924-925) — đường chết vì `Cast.problems` đã bắt friend thiếu/rỗng `lines_visit` (Cast.gd:200, 191-196). Phòng vệ hợp lý, giữ.
- **N3 — ghi trực tiếp `daily` không qua events:** đúng thiết kế, không phải lách — CONTRACTS.md:31 chốt "no handler, no events" cho cửa non-service; `try_consume` chính là API dành cho caller ngoài service (DailyRules.gd:7).
- **N4 — phạm vi sạch:** merge chỉ chạm đúng 9 file của WBS dòng G5; không đụng `SceneRebuilder` (an toàn ràng buộc AR4/G14), không đụng `gen_world.py`/`gen_transit.py`, `docs/` chỉ +1 dòng CONTRACTS, `.commandcode/` không đụng. `test_friends_visit.gd` không nằm trong `needs_assets.txt` — chạy được trên checkout sạch, đúng thiết kế (suite chỉ dùng rules + cast.json/base.json).

## Ghi chú quy trình

- Review này docs-only, đọc code ở chế độ chỉ đọc, không sửa code game, không push.
- Verdict commit trong clone `D:\Dev\game-r2-arch` (tái tạo @ `ae45528`) để PM gộp sạch.
- Chưa verify: cổng `[G]` CheckBase chạy bằng mắt trên máy thật (VerifyGame `--only=base`) — PM đang chạy lại nền trên `D:\game`, kết quả về PM chốt; code của [G] đã đọc từng dòng và hợp lệ.
