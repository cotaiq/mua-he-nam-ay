# Verdict R2 — G3 "TreeHouse + BasePanel" (review @main 8825224)

- Reviewer: @Architect · Ngày 16/11/2026 · Độc lập, đọc-only trên main `D:\game` @ `8825224` (merge `feat/r2-g3` = `19f65d7` + `f117a15`), clone review `D:\Dev\game-r2-arch` fast-forward `8a706ba → 8825224`.
- Đối chiếu: TECH-PLAN-R2 §3-G3 + AR2/AR4/AR7, PRD-R2 §5 US-11 (AC-11.1/11.2/11.5), UI-UX-R2 §2/§3, erratum `41f9342`.
- Phương pháp: đọc code + grep dẫn chứng; **không chạy lại suite** (PM đã tự chạy run_gate xanh trên D:\game, không cần lặp); không sửa code.
- Phạm vi diff khớp báo cáo SWE: 19 file, +1.474/−8 — không file lạ, không đụng `game/` ngoài 2 file mới + wire, không đụng `docs/`.

## Kết luận tổng: ⛔ REWORK — 1 lỗi chặn (R1), 1 dòng + 1 assert là xong

| # | Mục | Verdict |
|---|---|---|
| 1 | TreeHouse 5 cấp, bảng khối thuần, theo `profile/base` (AC-11.2/11.5) | ✅ ĐẠT |
| 2 | BasePanel 3 tab, data-driven, ConfirmSheet trước `base_upgrade {}` (AC-11.1) | ✅ ĐẠT |
| 3 | Erratum tên 3 cấp trong `base.json` (N1 của verdict G1 — đóng nợ) | ✅ ĐẠT |
| 4 | Wire HUD/router/menu check + Esc | ✅ ĐẠT |
| 5 | Hook SceneRebuilder tách commit riêng (AR4/G14) + CheckBase (AR7) | ✅ ĐẠT |
| 6 | Test +13, min_tests 1274→1287, README badge | ✅ ĐẠT |
| 7 | **Spawn hook thiếu `register_interactable(base)` — E ở chân thang chết trong game thật** | ⛔ REWORK |

## ⛔ R1 — TreeHouse không được đăng ký interactable (chặn AC-11 toàn mạch E)

Bằng chứng (đọc code, không đoán):
- `SceneRebuilder.gd:481-485` `_setup_base()` chỉ `new + setup + add_child` — **không** gọi `register_interactable(base)`. Grep toàn repo: 59 call site `register_interactable`, **không** chỗ nào đăng ký base/TreeHouse.
- Router chỉ biết các object trong `game.interactables`:
  - prompt: `game/ui/InteractionRouter.gd:180-184` — `for o in game.interactables: o.prompt()`
  - phím E: `InteractionRouter.gd:56-58` — `for o in game.interactables: o.interact()`
- Hệ quả trong game thật: đứng chân thang **không** có prompt "E · Căn cứ", nhấn E không mở Sổ căn cứ — `TreeHouse.prompt()/interact()` (:239-258) thành dead code qua router. Cửa vào BasePanel duy nhất (UI-UX-R2 §2 rule 1: "một cửa vào — E ở điểm tương tác") không hoạt động.
- Vì sao cổng không bắt được: unit test đi tắt router — `test_treehouse.gd:95-101` gọi `th.prompt()/th.interact()` trực tiếp; `test_base_hook.gd:64-68` gọi `scene._setup_base()` + `hud.open_base()` trực tiếp, không assert đăng ký. CheckBase **sẽ** bắt được (`CheckBase.gd:44-48`: `scene._prompt() == "E · Căn cứ"` + E mở panel) — đúng cổng `[G]` còn nợ chạy trên game thật.
- Fix (SWE, nhánh nhỏ, PM gộp): 1 dòng `register_interactable(base)` trong `_setup_base()` sau `add_child` (forwarder đã sẵn `SceneRebuilder.gd:1677`; pattern chuẩn: `SecretCave.gd:282`, `CoreWiring.gd:59-87`, `SceneAssembly.gd:115-118`) + 1 assert trong `test_base_hook.gd`: `check(scene.base in scene.interactables)`. `TreeHouse.priority() = 10` (:235-236) đã đúng thứ tự hỏi trước các interactable phổ thông.

## Chi tiết các mục ĐẠT

1. **TreeHouse (AC-11.2/11.5)** — `blocks_for(level)` thuần, strictly-additive từng cấp (`TreeHouse.gd:53-89`: level 0 = 1 ván; mỗi cấp chỉ thêm khối ⇒ 2 cấp không trùng silhouette); level chỉ đọc một chiều từ `BaseRules.level_of(profile/base)` (:99-103), rác state → 0; `refresh()` + poll 0.5 s (:160-165) bắt nâng cấp sau khi đóng panel và load lại save giữa chừng. Cửa "E · Căn cứ" đúng protocol duck-type (`prompt()/interact()/priority()`), tự đo khoảng cách `_near()` (:245-246).
2. **BasePanel (AC-11.1/11.2/11.5)** — giá 100% từ `BaseRules.cost()` (`BasePanel.gd:344-360`), tên cấp từ `base.json` (:93-99), vật liệu từ `materials.json` (:102-106); silhouette dùng lại **chính bảng** `TreeHouse.blocks_for` (:81-87) — panel và thế giới không thể lệch hình. ConfirmSheet 480×200 hiện **trước** khi `base_upgrade {}` rời panel (:405-418); tab gate đúng level: xưởng = `CraftRules.workshop_level()`, trưng bày = 3 (:61-66); từ chối vẽ lại từ `missing[]` của response (:509-526); level 5 "Đã đủ đẹp", không nút chết (:346-347). Panel không bao giờ tự trừ/ghi state — chỉ gửi `{}`/`{id}` cho service (AR2).
3. **base.json** — 3 tên erratum `41f9342` đúng: cấp 2 "Chòi câu cá", cấp 3 "Nhà sàn", cấp 5 "Biệt thự ven sông" (`assets/data/base.json:5-8`); giữ cấp 1/4. Nợ N1 (verdict G1) **đóng**. Test khóa cả erratum lẫn tuyệt vong tên cũ (`test_base_panel.gd:214-215`: "Nhà sàn" có, "cá sàn" không).
4. **Wire** — `GameHUD.open_base()/_base_free()/base_open()` clone đúng pattern album: không stack modal, khoá chuyển động, nhả/bắt chuột, Esc biết panel (`GameHUD.gd` diff +49); `InteractionRouter._ui_menu_active()` +2 dòng biết panel — đúng ràng buộc "bắt buộc" UI-UX-R2 §2.3.
5. **Kỷ luật AR4/AR7** — hook `SceneRebuilder` ở commit riêng `f117a15`, tách khỏi `19f65d7` (không trộn G14); CheckBase đúng AR7: domain `base`, không domain mới; VerifyGame +3 dòng.
6. **Test** — 9 `test_base_panel` + 3 `test_treehouse` + 1 `test_base_hook` = +13, min_tests 1274→1287 đúng số thật, README badge 1.287 đồng bộ. Chất lượng: khóa ConfirmSheet trước request (:149-171), khóa vẽ lại từ state (:174-192), silhouette khác nhau từng cặp cấp (:253-259), gate tab theo level (:100-112), rác state không crash (:68-83).

## Chốt 2 điểm PM hỏi

- **WRITABLE_EXACT ở G3: KHÔNG thêm gì.** `LocalService.gd:22` vẫn đúng 2 khoá từ G1/G2 (`profile/base`, `profile/crafts`); TreeHouse + BasePanel thuần đọc qua `get_at`. G6 vẫn chỉ còn việc ghi đúng plan.
- **Path `game/ui/BasePanel.gd`** (TECH-PLAN-R2) thay cho `game/ui/base/` (đề xuất UI-UX-R2 §9.1): **xác nhận theo TECH-PLAN** — bản ratified muộn hơn, mọi preload đã trỏ đúng; không đổi.

## Ghi chú không chặn

- N1: dòng "Còn thiếu …" chỉ liệt kê vật liệu thiếu đầu tiên (`BasePanel.gd:378-381` break) — đủ thông tin vì mỗi dòng có ✗ thiếu riêng; chấp nhận, G4 chỉnh nếu UI-Designer muốn.
- N2: nút "Chế" không disable khi thiếu nguyên liệu — chủ đích "service là cổng" (AR2), lỗi `no_materials` hiện `missing[]`; đúng hướng, giữ.
- N3: 2 nút chân Ngủ/Bản đồ (UI-UX-R2 §3) chưa có — thuộc G4 (AC-14.x, `treasure_spots`), đúng phạm vi TECH-PLAN §3-G4.
- N4: prompt hiện cả ở level 0 — đúng UI-UX-R2 §2 (cấp 0 vẫn mở panel, tab Nâng cấp là nơi mua cấp 1).

## Chưa verify (nói thẳng)

- Không chạy lại suite/parse (PM đã chạy xanh trên D:\game; chỉ thị không lặp).
- Cổng `[G]` VerifyGame `--only=base` chưa chạy trên game thật — **dự kiến ĐỎ 2 check** `CheckBase.gd:44-48` (prompt + E mở panel) cho đến khi R1 được sửa. Sau khi SWE fix R1, PM chạy `--only=base` để đóng cổng `[G]` của G3.
