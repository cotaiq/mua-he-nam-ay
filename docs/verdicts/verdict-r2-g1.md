# Verdict review G1 — base camp core (R2)

- Người review: @Architect · Ngày: 2026-11-16
- Đối tượng: main `D:\game` @ `cbae0cc` (merge của `feat/r2-g1` = `496e8cb` + sidecar `6d81899`), đọc chỉ-đọan (read-only). Clone review fast-forward tới `41f9342` trước khi ghi verdict này.
- Phương pháp: đọc từng file code/test/data thực tế + đối chiếu `docs/PRD-R2.md` §4-G1, `docs/TECH-PLAN-R2.md` §3-G1 + AR1/AR2/AR7. **Tôi không chạy lại test** — mọi số gate trích từ output của SWE (chạy trong clone) và PM (chạy `run_gate` trên `D:\game`, ALL GREEN 1.260).

## Kết luận tổng: ✅ ĐẠT — không rework

| # | Mục | Verdict | Dẫn chứng chính |
|---|---|---|---|
| 1 | `assets/data/base.json` | ✅ ĐẠT | 5 cấp, giá 200/600/1.500/3.500/8.000 xu đúng spec §4; cả 6 id vật liệu tồn tại trong `materials.json` (tre/go/day_thung/sat_vun/da_mau/ngoc_hang) |
| 2 | `game/core/BaseRules.gd` | ✅ ĐẠT | Thuần, mọi con số đọc từ bảng; `max_level()` parse key chuỗi JSON (BaseRules.gd:33-39); `level_of()` rác → 0, clamp 0..5 (BaseRules.gd:44-50) |
| 3 | `game/core/actions/BaseActions.gd` | ✅ ĐẠT | Mục tiêu LUÔN = state+1 (BaseActions.gd:33); `level:99`/chuỗi/1.5 → `bad_level` trước khi định giá, không ghi gì (BaseActions.gd:40-43, test khóa tại test_base_actions.gd:91-102); `cannot_afford` kèm `missing[]` đúng thứ tự cost (BaseActions.gd:44-46) |
| 4 | Atomic | ✅ ĐẠT | Từ chối trả về không events → service không apply (LocalService.gd:55-56); nhánh apply có cửa kép `_validate` + `_affordable` trước khi ghi (LocalService.gd:58-63); test khóa tại test_base_actions.gd:60-74 |
| 5 | `DataStore.base_problems_in` | ✅ ĐẠT | Cấp nguyên 1..5 không hụt từ 1, xu nguyên > 0, id vật liệu phải có trong materials.json, số lượng > 0 (DataStore.gd:196-227); móc vào `problems()` (DataStore.gd:91) — ADR-07/AC-11.7 |
| 6 | `LocalService` | ✅ ĐẠT | Xem 2 quyết định (a)(b) dưới |
| 7 | `CONTRACTS.md` cùng commit (AR2) | ✅ ĐẠT | State `profile/base {level, built_day}` + section BaseActions đủ 3 mã lỗi + quy tắc không tin params (CONTRACTS.md:72-74), cùng commit `496e8cb` |
| 8 | Test coverage vs §3-G1 | ✅ ĐẠT | 14 test (plan ~10): đủ determinism ×2, biên/rác, happy, chain cấp 2, từng mã lỗi, atomic, registered-mọi-service, **đối chiếu `cost(n)` khớp `base.json` đọc 2 phía từ bảng — không hardcode giá** (test_base_rules.gd:12-28) |
| 9 | `min_tests` 1246 → 1260 | ✅ ĐẠT | Đúng bằng số test thêm (`.github/ci/min_tests.txt` = 1260, README update cùng commit) |
| 10 | `6d81899` sidecar `.uid` | ✅ ĐẠT | Commit chore riêng, đúng quy ước mọi test đều có `.uid` — lấp chỗ thiếu từ merge R3, không phải code G1 |

## 2 quyết định SWE flag — chốt

### (a) `profile/base` vào `WRITABLE_EXACT` từ G1 (plan để G6) → ✅ XÁC NHẬN
Lỗi thứ tự nằm trong **chính kế hoạch của tôi** (TECH-PLAN-R2 §3-G1 đòi `base_upgrade` chạy được + có test, nhưng §3-G6 mới mở đường ghi). Không có `profile/base` trong `WRITABLE_EXACT` thì `Events.put` fails `_valid_path` → toàn bộ happy-path G1 đỏ. SWE sửa đúng: thêm ở G1 (LocalService.gd:20), G6 chỉ còn `profile/crafts` + save v6 migration. Ghi nhận điều chỉnh phạm vi G6: **bỏ `profile/base` khỏi danh sách file G6 đụng** (chỉ còn `SaveGame.gd` VERSION 6, `WRITABLE_EXACT += profile/crafts`, migration).

### (b) Register trong `LocalService.setup()` thay vì CoreWiring → ✅ XÁC NHẬN
Đúng plan: §3-G1 cột file ghi rõ "`LocalService.gd` (register)" (TECH-PLAN-R2 dòng 87). Base camp không cần scene; đăng ký ở scene wiring sẽ làm mọi test phải dựng scene mới gọi được `base_upgrade`. Test khóa hành vi này (test_base_actions.gd:25-27).

## Ghi chú không chặn (không cần rework)

- **N1 — tên 5 cấp chưa áp erratum:** `base.json` @ G1 vẫn dùng tên cũ ("Chòi cá sàn"/"Nhà cá sàn"/"Biệt thự cá sàn"); ProductSpec đã chốt tên mới trong erratum `41f9342` (SAU merge G1). Theo chính erratum, SWE áp vào `base.json` ở gói kế tiếp — **PM thêm 1 dòng vào checklist G2**: đổi 3 name trong `base.json` (data-only, AC-11.7 không ảnh hưởng vì name không rỗng, UI đọc tên từ data).
- **N2 — test hơi mỏng dữ liệu:** `test_base_actions.gd:74` lấy `c.materials.keys()[1]` (vật liệu thứ 2 của cấp 1) — nếu sau này re-balance cấp 1 còn 1 vật liệu thì test lỗi index, không phải bug game. Để dành sửa nhỏ khi đụng tới, không-blocking.
- **N3 — `level` param trùng cấp kế tiếp được dung nhận** như "xác nhận" (BaseActions.gd:40-43): đã ghi rõ trong CONTRACTS; chấp nhận. Nếu muốn siết tuyệt đối sau này, chỉ cần đổi 1 dòng + 1 test.
- **N4 — flaky `test_paintball_arena`:** SWE gặp 1 lần đỏ không liên quan G2/G1, chạy lại xanh — dạng flaky timing đã biết trước đây, không thuộc phạm vi review này.

## Ghi chú quy trình
- Review này docs-only, đọc code ở chế độ chỉ đọc, không sửa code, không push.
- Verdict commit trong clone `D:\Dev\game-r2-arch` (đã fast-forward lên `41f9342` để PM gộp sạch).
