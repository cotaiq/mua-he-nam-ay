# Verdict review G2 — workshop crafts (R2)

- Người review: @Architect · Ngày: 2026-11-16
- Đối tượng: main `D:\game` @ `25696e3` (merge của `feat/r2-g2` = `7b792d0`, 14 file +552/−15), đọc chỉ-đọc (read-only). Clone review fast-forward `baace16` → `25696e3` trước khi ghi verdict này.
- Phương pháp: đọc từng file code/test/data thực tế + đối chiếu `docs/PRD-R2.md` AC-12.1→12.5, `docs/TECH-PLAN-R2.md` §3-G2 + AR1/AR2. **Lần này tôi tự chạy cổng độc lập trên `D:\game` @ `25696e3`** (không chỉ trích số PM/SWE):
  - Parse: `PARSE CHECK ALL: 295 files scanned, failures: 0`
  - Suite: `TESTS PASSED: 1274 run, 0 failed, 0 skipped` (exit code 1 dù pass — quirk engine đã biết từ R1, chuẩn CI đọc stdout, `ci_check.py` đã đúng)

## Kết luận tổng: ✅ ĐẠT — không rework

| # | Mục | Verdict | Dẫn chứng chính |
|---|---|---|---|
| 1 | `assets/data/crafts.json` | ✅ ĐẠT | 6 món đúng tên spec §4 (can_cau/na_cao_su/cuoc/binh_tuoi/den_pin/kiem_go — AC-12.2), `workshop_level: 2` (AC-12.1), `min_base` 2/2/2/3/3/4, `n: 1`; nguyên liệu + kết quả nằm hết trong data, code không hardcode |
| 2 | `game/core/CraftRules.gd` | ✅ ĐẠT | Thuần; `recipe()` rác → `{}` (CraftRules.gd:22-24); `min_base_of` clamp `workshop_level..MAX_LEVEL` (CraftRules.gd:46-50); gate duy nhất `can_craft` đúng thứ tự bad_recipe → locked → no_materials (CraftRules.gd:67-77) |
| 3 | `base_craft` 4 mã lỗi (AR2) | ✅ ĐẠT | `bad_recipe` trước (BaseActions.gd:72-75); `locked`/`no_materials` qua đúng 1 gate, `no_materials` kèm `missing[]` theo thứ tự công thức (BaseActions.gd:76-81, CraftRules.gd:81-86); `bag_full` kiểm **TRƯỚC** khi build events spend (BaseActions.gd:84-85 đứng trước 86-91) — craft không bao giờ "nửa chừng" vào mailbox |
| 4 | Atomic | ✅ ĐẠT | Cửa kép `_validate` + `_affordable` rồi mới apply (LocalService.gd:59-65); test khóa từng nhánh: no_materials không trừ + không ghi ledger (test_base_actions.gd:195-212), bag_full không trừ + không cấp (test_base_actions.gd:217-232) |
| 5 | Ledger `made` | ✅ ĐẠT | `after_craft` preserve mọi key khác của `profile/crafts` — sẵn chỗ cho display pointer G4 (CraftRules.gd:103-110, test test_crafts.gd:105-121); ghi bằng 1 `Events.put` cùng request với spend/grant |
| 6 | `DataStore.crafts_problems_in` (AC-12.5, ADR-07) | ✅ ĐẠT | Móc vào `problems()` (DataStore.gd:92); bắt đủ hình hỏng: workshop_level sai khoảng, recipe rỗng, result không có trong Items, vật liệu treo, amount 0, min_base dưới cửa xưởng, thiếu name, id có slash (DataStore.gd:241-276); test từng hình (test_data.gd:37-55) |
| 7 | AC-12.4 không vật liệu chết | ✅ ĐẠT | Cả 6 id `materials.json` (tre/go/day_thung/sat_vun/da_mau/ngoc_hang) đều được ≥1 công thức dùng — đối chiếu thực tế data; test đọc **2 phía từ bảng**, không hardcode (test_crafts.gd:35-44) |
| 8 | CONTRACTS.md cùng commit (AR2) | ✅ ĐẠT | State `profile/crafts = {made: {recipe id: count}}` + section BaseActions mở rộng đủ `base_craft` với 4 mã lỗi + quy tắc không tin params (CONTRACTS.md:72-75), cùng commit `7b792d0` |
| 9 | Test coverage vs §3-G2 | ✅ ĐẠT | +14 test đúng plan "~12": 6 `test_crafts` (T1: dead-material, shape bảng, gate theo cấp, từng lỗi, ledger, determinism) + 7 `test_base_actions` US-12 (T2: happy, locked, no_materials atomic, bag_full, bad_recipe, không-túi → mailbox) + 1 `test_data` (T3) |
| 10 | `min_tests` 1260 → 1274 | ✅ ĐẠT | Đúng bằng +14 (`.github/ci/min_tests.txt` = 1274, README badge 1.274 cùng commit); tôi chạy thật được đúng 1274/0 |

## 2 điểm SWE flag — chốt

### (a) `profile/crafts` vào `WRITABLE_EXACT` từ G2 (plan để G6) → ✅ XÁC NHẬN
Đúng đúng pattern G1 mà tôi đã chốt ở verdict `baace16`: handler tồn tại được thì `Events.put` phải qua được `_valid_path` ngay (LocalService.gd:22, `_valid_path` LocalService.gd:122-130) — để G6 mới mở đường thì toàn bộ happy-path `base_craft` đỏ từ G2. AR1 chính là luật "mỗi đường state là 1 object duy nhất, handler ghi bằng `Events.put`" — impl tuân thủ AR1; cột Events của bảng AR2 ghi "add `made`" chỉ là mô tả lỏe, không phải đòi hỏi event-type riêng. **Phạm vi G6 thu hẹp tiếp**: chỉ còn `SaveGame.gd` VERSION 6 + migration M1–M7 (WRITABLE_EXACT giờ đã đủ cả 2 đường).

### (b) `Inventory.space_for(id, n)` — file ngoài danh sách plan → ✅ XÁC NHẬN
- **Ăn khớp logic túi hiện có**: mirror chính xác thuật toán `add()` (Inventory.gd:19-36): room = phần trống trong các stack chưa đầy của đúng id + mỗi slot tự do nhận 1 stack đầy `_stack(id)`, cap ở `n` (Inventory.gd:43-51). Không đụng mutation, không đổi slot — thỏa contract "read-only access to svc.inventory" (CONTRACTS.md:22).
- **Hệ quả bắt buộc của AR2**: không có `space_for` thì không kiểm được `bag_full` trước khi trừ. File nằm ngoài cột file G2 của plan là sót **của plan**, không phải tùy tiện của SWE.
- Test bao cả 2 chiều: túi đầy đặc + 1 slot tự do là đủ (test_base_actions.gd:217-236).

## Ghi chú không chặn (không cần rework)

- **N1 — nợ chuyển tiếp (rơi từ checklist):** `base.json` vẫn còn tên 5 cấp cũ ("Chòi cá sàn"/"Nhà cá sàn"/"Biệt thự cá sàn") — erratum `41f9342` (đổi cấp 2 → Chòi câu cá, cấp 3 → Nhà sàn, cấp 5 → Biệt thự ven sông) chưa được áp. Verdict G1 (N1) hẹn "vào checklist G2" nhưng G2 không đụng `base.json` (đúng phạm vi G2) — **PM chuyển tiếp vào checklist G3**: sửa 3 dòng `name` trong `base.json`, data-only, không ảnh hưởng AC-11.7.
- **N2 — lệch nhỏ fallback `workshop_level`:** khi bảng hỏng, `crafts_problems_in` coi wl_int = 1 (DataStore.gd:246) trong khi `CraftRules.workshop_level()` fallback 2 (CraftRules.gd:28-32). Vô hại: bảng hỏng đã đỏ ở problems() từ dòng 244-245 trước khi ai kịp đọc runtime. Không sửa.
- **N3 — vi tế:** `can_craft` gọi `materials_of(d)` 2 lần trong loop (CraftRules.gd:74-75). Hiệu năng không đáng kể, không đổi trong G2.
- **N4 — exit code suite:** `run_tests.gd` exit 1 dù `TESTS PASSED: 1274 run, 0 failed` (bản chạy của tôi trên `D:\game` hôm nay). Quirk đã biết từ R1; CI đọc stdout qua `ci_check.py` là đúng — ghi lại để ai đọc log thô đừng báo nhầm đỏ.

## Ghi chú quy trình
- Review này docs-only, đọc code ở chế độ chỉ đọc, không sửa code game, không push.
- Verdict commit trong clone `D:\Dev\game-r2-arch` @ `25696e3` (đã fast-forward) để PM gộp sạch.
