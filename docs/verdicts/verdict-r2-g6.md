# Verdict review G6 — Save v6 + migration M1–M7 (R2)

- Người review: @Architect · Ngày: 2026-11-16
- Đối tượng: clone `D:\Dev\game-r2-swe6` @ nhánh `feat/r2-g6`, HEAD `773aa32`, base `058d104` (main), 4 commit: `89c2eb9` (VERSION 6 + chain), `4f6804d` (ma trận M1/M2/M3/M7), `cc7aa30` (K7 .bak + M4/M5/M6), `773aa32` (.uid). Đọc chỉ đọc — không sửa, không push, không đụng `D:\game`.
- Phương pháp: đọc code/test thật từng commit, đối chiếu `docs/PRD-R2.md` §6 (ma trận M1–M7, dòng 165–179), AC-16.1–16.3, `docs/TECH-PLAN-R2.md` G6 + AR1, `docs/TECH-PLAN.md` ADR-05 (5 quy tắc migration). **Tự chạy lại cổng + suite save trên clone** (không tin báo cáo SWE).

## Lệnh đã tự chạy (kết quả thật, hôm nay 16/11)

```
powershell -File tools\asset_opt\run_gate.ps1 -GameDir D:\Dev\game-r2-swe6
  → parse ok / tests ok / smoke ok → GATE: ALL GREEN
python tools\test_parallel.py 2 -- --only=test_save
  → TESTS PASSED: 33 run, 0 failed, 0 skipped
python tools\test_parallel.py 1 -- --only=adv_save
  → TESTS PASSED: 5 run, 0 failed, 0 skipped
gate_tests.log: TESTS PASSED: 1159 run, 0 failed, 141 skipped (= 1300 = min_tests.txt)
git show 058d104:game/core/LocalService.gd        → WRITABLE_EXACT đã có profile/base + profile/crafts
git show 4f6804d/cc7aa30:.github/ci/min_tests.txt → 1293 → 1300 (bump đúng từng commit)
git status --porcelain (clone r2-swe6, sau gate)  → cây sạch (gate log bị .gitignore:12 *.log)
```

## Kết luận chung: ĐẠT — không rework

Tuyên bố của SWE tự kiểm chứng lại **đúng từng số**: gate ALL GREEN; 1159 run / 0 failed / 141 skipped = đúng min_tests 1300; suite save 38/0 (33 `test_save*` + 5 `test_adv_save_v5` = 26 cũ + 12 mới).

| # | Mục | Verdict | Căn cứ chính (file:dòng) |
|---|---|---|---|
| M1 | v4 → (v5) → v6 chuỗi | ĐẠT | `read()` chain v1..v5 đầy đủ (SaveGame.gd:148–159); `_migrate_v5` đặt v=6 rồi gọi `_migrate_v6` (SaveGame.gd:69–71); test mô phỏng đúng đường người chơi v5 đi (`_as_the_v5_game_saved_it` gọi `_migrate_v4` như bản v5 cũ, test_save_migration.gd:86–104); xu/materials/quests/seed giữ nguyên, base/crafts bù — chạy xanh |
| M2 | v4 → v6 trực tiếp = M1 từng khoá | ĐẠT | `_diff` đệ quy so từng khoá/mảng, mismatch nêu đúng đường dẫn (test_save_migration.gd:28–51, 108–117); hai đường reach v6, diff rỗng |
| M3 | v5 → v6 giữ album/diary + **biến thể đã có sẵn base/crafts** | ĐẠT | Album/tem/diary/diary_day/xu giữ nguyên (test_save_migration.gd:120–137); biến thể v5 mang sẵn `base {level 3, built_day 88}` + `made {can_cau 4, kiem_go 1}` KHÔNG bị bù đè (test_save_migration.gd:143–154) — fill chỉ thay khi không phải Dictionary (SaveGame.gd:88, 91): đúng AC-16.3, đúng trọng tâm PM giao |
| M4 | v6 round-trip không đổi ngữ nghĩa | ĐẠT | Ghi→đọc→ghi→đọc 2 vòng: `_diff` rỗng cả 2 vòng + `JSON.stringify` bằng byte (test_save_v6.gd:83–95) |
| M5 | v6 thiếu khoá → bù mặc định, không crash | ĐẠT | Bù đúng default `{level:0,built_day:0}` / `{made:{}}`, phần còn lại giữ, apply ra level 0 / made 0 (test_save_v6.gd:98–112); 3 shape thù địch (no core / core là array / profile rác) đọc + apply không crash, `_apply_core` tự heal (test_save_v6.gd:118–127) |
| M6 | Sai kiểu → bù mặc định, giữ phần còn lại | ĐẠT | `base:"junk"` thay bằng default; `crafts.made:"junk"` thay `{}` nhưng `crafts.note` + xu + stats sống sót (SaveGame.gd:87–96 dùng `is Dictionary` thay vì xoá cả object; test_save_v6.gd:130–149) |
| M7 | File hỏng → save mới + `.bak` giữ byte cũ | ĐẠT | Parse lỗi → `_keep_unreadable` + return `{}` (SaveGame.gd:137–146); `.bak` giữ đúng byte `"not json {"`, save mới ghi đè lên đọc lại được (test_save_migration.gd:157–168) |
| K7 | `.bak` trước mỗi lần ghi đè | ĐẠT | `write()` copy trước khi mở WRITE (SaveGame.gd:23–31); lần đầu chưa có file → không tạo `.bak` (đúng); `.bak` = bản trước chứ không phải bản mới (test_save_v6.gd:152–163); byte-giữ qua `DirAccess.copy_absolute` cùng cơ chế `_keep_unreadable`; best-effort (copy hỏng không chặn save) — đúng ý ADR-05 rule 4 |

## 2 quyết định kỹ thuật SWE tự chốt — cả hai XÁC NHẬN

**(1) Tên hàm `_migrate_v5` (chain v5→v6) + `_migrate_v6` (normalize v6) — XÁC NHẬN.**
Convention có từ v1: `_migrate_v1` v1→v2, `_migrate_v2` v2→v3, `_migrate_v3` v3→v4, `_migrate_v4` v4→v5 — tức `_migrate_vN` = "rời KHỎI vN". Đặt bước chain là `_migrate_v6` sẽ phá quy tắc và **đụng tên ngay tại bump v7** (bước v6→v7 lúc đó buộc gọi `_migrate_v6` — trùng tên, gây nhầm). TECH-PLAN-R2 G6 ghi "`_migrate_v6`" chỉ nói đến hàm shape v6 — hàm này tồn tại đúng tên. Cả hai hàm thuần dict (ADR-05 rule 1), M2 chứng minh chain = shortcut (rule 2).

**(2) `LocalService.gd` KHÔNG đụng — XÁC NHẬN.**
`git show 058d104:game/core/LocalService.gd`: `WRITABLE_EXACT` đã chứa `profile/base` + `profile/crafts` từ G1/G2 (đúng 2 verdict `baace16`/`8a706ba` của chính tôi). Plan ghi "WRITABLE_EXACT +=" viết trước khi G1/G2 thêm sớm — thêm lại sẽ tạo phần tử trùng trong const array. Không thêm là đúng.

## Hồi quy save cũ (v5 trở xuống) — KHÔNG hỏng

- Suite v4/v5 chỉ **dời version gate** 5→6 đúng pattern W1.15 (lần bump v5 cũng dời gate v4); mọi content check (xu, album, diary, treasure, coins, v2/v3 chain) giữ nguyên — xem diff `89c2eb9` trên `test_save_v4/v5/adv_save_v5`.
- Toàn bộ 1300 test xanh trên clone (tự chạy), gồm 38 test save: không có tham chiếu `VERSION == 5` nào sót (grep xác nhận).
- `read()` từ chối v ngoài 1..6 như cũ; v="5" (string) và 5.9 (float) vẫn migrate an toàn (test_adv_save_v5 xanh).
- Cổ chốt K7 người chơi thật: `.bak` chỉ thêm khi file đã tồn tại — lần chơi đầu không sinh file rác.

## min_tests từng commit — bump đúng

| Commit | min_tests | Test mới |
|---|---|---|
| 89c2eb9 | 1288 (giữ) | 0 mới (chỉ sửa gate 3 suite cũ) |
| 4f6804d | 1293 | +5 (M1, M2, M3, M3-biến-thể, M7) |
| cc7aa30 | 1300 | +7 (version, M4, M5, M5-hostile, M6, K7, idempotent) |
| 773aa32 | 1300 | 0 (.uid 2 file) |

Đúng luật "bump cùng commit thêm test", README badge 1.300 cùng commit.

## Ghi chú không chặn (không cần rework)

- **N1 — "1 dòng log" của M5 không được test assert**: `_migrate_v6` in đúng 1 dòng gộp các khoá được bù (SaveGame.gd:97–98), nhưng suite không capture stdout. Hành vi đúng; nếu muốn khít spec tuyệt đối thì thêm assert log ở G14a — không chặn.
- **N2 — heal chỉ ở cấp khoá**: `base` là Dict nhưng thiếu `built_day` bên trong sẽ không được bù (chỉ bù khi cả khoá sai kiểu). Đúng phạm vi ADR-05 rule 3 ("khoá thiếu/sai kiểu"), reader `BaseRules.level_of` chịu JunkShape — không sửa.
- **N3 — `_migrate_v6` chạy ở mỗi lần `read()` save v6**: chủ ý thiết kế (M5 heal file tay sửa), idempotent có test riêng (test_save_v6.gd:166–175); save khỏe không log, không đổi gì.
- **N4 — `.bak` chỉ giữ đúng 1 bản trước**: mỗi ghi đè lại `.bak` cũ. Đúng luật ADR-05 rule 4 ("giữ `.bak` trước khi ghi đè", số ít); 2 tầng rollback là vượt phạm vi.

## Ghi chú quy trình

- Review docs-only; đọc code ở chế độ chỉ đọc; gate tự chạy trong clone (log bị gitignore — cây `game-r2-swe6` sạch, `git status --porcelain` rỗng); không push, không merge, không deploy.
- Verdict commit trong clone `D:\Dev\game-r2-arch` @ `7b4982e` (docs-only) để PM gộp sách.
