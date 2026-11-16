# game/core contracts

State (`CoreState.data`, JSON only):

    version: int
    profile:  name, gender ("boy"|"girl"|"" = not chosen yet; an unset or unknown value plays as a boy), seed (int, set once), xu (int, only without Inventory),
              flags {id: value}, unlocks [id], materials {id: int}, pages {id: int},
              pity {table_id: int}, mailbox {item_id: int}, reputation (int),
              base {level: int, built_day: int} (the camp, US-11)
    season:   id (String), stamps (int), claimed {reward_id: true}
    daily:    day (core day index, int), counters {key: int}
    quests:   {quest_id: {...}}   (owned by QuestRules, plan 3)
    story:    {story_id: {...}}   (owned by StoryRules, plan 6)

Rules:
- Only LocalService.apply() (plan 1) and the Rules functions it calls write State.
- Xu and items live in game/life/Inventory.gd while there is one; LocalService is the adapter.
- Random that must be reproducible uses SeededRng with parts [purpose, player seed or season index, object id].
- Day boundaries use GameClock.core_day_index() (the day starts at 6:00 local), never the in-game minute. real_day_index() (midnight) is for other systems only.

Handler rules (actions registered on LocalService):
- Handlers are pure: read state, return events. Never call set_at/add_int/DailyRules.try_consume or a mutating inventory.* (add/remove/coins); read-only access to svc.inventory (count/has/slots/max_slots) is allowed; never mutate DataStore tables. State writes are events: Events.add(path, n) and Events.put(path, value), only under quests/, story/, daily/counters/, profile/pity/, season/claimed/, profile/flags/, profile/mailbox/, profile/album/, profile/diary, profile/diary_day, world/ and the exact paths profile/reputation, profile/name, profile/gender, profile/base and profile/crafts (the last two of the first three only through profile_set). The service rolls the day before every handler, so a handler reads DailyRules.used/remaining and returns Events.add("daily/counters/<key>", n).
- Handlers never take progress/lock state from params (e.g. which chests are open): they read it from state. Params carry only the intent (which chest, which item); anything the client could forge (opened flags, discounts, prices) is checked against state or clamped from the data files.
- Never randi()/randf(): use SeededRng with parts [purpose, player seed, object id, a stored counter].
- Never trust amounts or ids from params without checking them. The service refuses grant/spend with n <= 0 or a non-whole n (bad_amount), a bad id (empty, contains "/" or "|", unknown item: bad_id) and a bad state path (bad_path), and the whole request fails atomically.
- UI calls `await service.request()`, never request_now (tests only). events_emitted is the only UI channel for results: do not toast r.events again.
- A listener of events_emitted that calls request() runs nested inside the outer request: do it via call_deferred.
- Known limits for a NetService: xu and items live in Inventory, XP in PlayerStats (not CoreState); without an inventory every item grant goes to the mailbox.
- Day boundaries: GameClock.core_day_index() (6:00 local).
- Daily counters are flat keys (daily/counters/<key>, no further '/'), e.g. board, pocket, bounty, sold_<item id>.
- A refusal that must still write state (a wrong chest answer locks the chest): return {"ok": false, "error": ..., "events": [...], "apply": true}. LocalService validates and applies those events like ok events (bad_path / cannot_afford still refuse everything) and still returns ok == false and the error to the caller. Only the events of the handler are applied; the returned events are what was applied.
- Extra result fields: any key of a handler result other than ok / error / events / apply (a "puzzle", a "wait" in seconds) is passed to the caller as it is, on ok and on refusals.
- Time: svc.now.call() is unix seconds (GameService.now); tests set svc.now to fake it. Real-time locks use it; day rules use the core day.

QuestActions (game/core/actions/QuestActions.gd, rules in QuestRules.gd, data in assets/data/quests/<group>.json):
- State: quests/<id> = {s: "active"|"done", step, n, day}; an abandoned quest is put as {}. A "daily" quest whose q.day != today counts as not done (and an unfinished one has expired; quest_event skips it).
- quest_accept {id}: errors no_quest, active, done, locked, level, board_full (giver "bang_tin" and daily/counters/board >= PriceRules.cap("board", 3)). Events: put quests/<id>, add daily/counters/board (board jobs), toast.
- quest_event {type, target?, kind?, item?}: what happened (talk, go_to, collect, deliver via talk, subdue, solve, win). Progress comes only from the active quests in state and the bag count, never from params (an "n" param is ignored). Each active quest moves at most one step per event; a collect step already satisfied by the bag passes at once. deliver spends the items (Events.spend) and the last step puts s: "done" plus the reward grants and a toast.
- quest_abandon {id}: active and not auto only.
- The player's level is svc.level.call() (GameService.level, set by SceneRebuilder); tests use svc.set_meta("include_test", true) to see the test_only fixture quests.

ChestActions (game/core/actions/ChestActions.gd, data in assets/data/chests.json + pages.json + loot_tables.json cave_chest, puzzles in PuzzleRules):
- State: profile/flags/chests/<id> = {opened, attempt, locked_until (unix s)}; missing or wrong-typed fields count as fresh. Never taken from params.
- The puzzle is made again from PuzzleRules.generate(kind, tier, [profile/seed, chest id, attempt]) each time (kind and tier from chests.json); a wrong answer bumps attempt, so the next puzzle differs.
- chest_puzzle {id} -> {ok, puzzle}: the puzzle with every top-level key starting with "_" removed; no events. Errors: bad_chest, opened, locked (with "wait": seconds left, at most lock_seconds).
- chest_try {id, answer}: right -> events: put the chest state (opened, locked_until 0), LootRules.roll_for(svc, "cave_chest", id, chest tier) (pity may lift the tier, never lower it), a toast per thing ("Nhận: 2 × Đá màu", "Nhặt được một trang Định thân pháp (2/3)"), and when a technique's pages reach `need` with this grant Events.unlock(unlock id) + a toast. Wrong -> {ok: false, error: "wrong", wait, apply: true} with the state put {opened: false, attempt + 1, locked_until: now + lock_seconds}. Also bad_chest, opened, locked.
- chest_key {id}: a thuong / tot chest that is not open and a chia_van_nang in the bag -> spend the key and open the chest like a right answer (a wrong-answer lock does not stop it). Errors: bad_chest, opened, key_too_weak (tier hiem or higher), no_key.

StoryActions (game/core/actions/StoryActions.gd, rules in StoryRules.gd, data in assets/data/stories/<id>.json; the file name is the story id, "test_only": true hides a table unless svc.set_meta("include_test", true)):
- State: story/<id> = {step, done}; a finished story has step == steps.size(). Never taken from params.
- Steps (linear): bedtime (storybook scene, played when the player sleeps at home), quest, cutscene, dialogue. A quest step becomes the generated quest `story_<id>_<i>` (giver "story", auto, repeat once, no rewards of its own; QuestRules.defs merges StoryRules.quest_defs). Only the LAST step may have "rewards" ([{kind, id, n}]); they are paid with the done event.
- story_start {id}: errors no_story, started, done, locked (requires: done_quests all done, stories_done all finished). Events: put story/<id>, and when step 0 is a quest the quest is put active + a toast.
- story_step {id, step?}: leaves the current step. Quest step: only when quests/story_<id>_<i>/s == "done" (else not_ready); bedtime / cutscene / dialogue: the client reports it was seen (they pay nothing). Optional step = the index the client believes it is on (else wrong_step). Errors: no_story, not_started, done, wrong_step, not_ready. Events: put story/<id>, start the next quest step's quest; on the last step done: true + rewards + Events.unlock("story_<id>") + toast.
- Step fields for the friends (game/story/Friends.gd, validated by StoryRules.validate): `party`: bool, the three friends follow the player while the step is current; `hint`: what a friend says on E during the step: a string or an array of strings (Cái Hoa's, the puzzle girl), or an object {ti|hoa|teo: string or array of strings} (a friend without an entry says a line of his own from cast.json). Anything else, an unknown friend id or an empty text is a validation problem and the story is skipped.
- StoryRules.available(stories, story_state, quest_state) lists the ids not started with requires met, by chapter then table order.

ProfileActions (game/core/actions/ProfileActions.gd, the character creation of a new game, game/story/CharacterCreate.gd):
- profile_set {name, gender}: name is 1-16 characters after trimming, letters (any script), digits and spaces only, no control characters; gender is exactly "boy" or "girl". Errors: bad_name, bad_gender (nothing is written on a refusal). Events: put profile/name, put profile/gender. Nothing else in params is read.
- The opening (game/story/Opening.gd) runs only while profile/name is empty; SaveGame.gender_of(core) gives "boy" or "girl" for the player model.

AlbumActions (game/core/actions/AlbumActions.gd, rules in AlbumRules.gd, data in assets/data/album.json — 40 items, 5 tabs; W1.11):
- State: profile/album/<kind>/<id> = {day: int, place: String}; no key = not met yet. AlbumActions.gd is the only file that names the path (AC-07.3); the hooks all go through its note() door (W1.13).
- album_see {kind, id, place?}: kind must be one of the four hook groups ca/hoa/con_trung/vat_pham_hang ("tem" is refused: stamps are derived, D-ALB-3), id must be an album item of that group (AlbumRules.has — anything a client made up is bad_id). First sight: put the record (day = svc.day(), place) + one toast ("Đã ghi vào bộ sưu tập: <tên>"); second sight: {ok, is_new: false} and no events (AC-07.4). Returns {ok, is_new, completion: {seen, total}}.
- album_tem_sync {}: idempotent; derives the 8 stamps of AlbumRules.STAMPS from state only — tem_khai_so always, tem_ca_dau/tem_hoa_dau/tem_vuon_dau/tem_hom_dau from what album_see recorded, the three story stamps from story/<id>/done. Events: a put + a toast per newly granted stamp. Returns {ok, granted: [ids]}. Called when the album opens and every new day (W1.13).
- note(game, kind, id, place) (W1.13): the one door every hook calls; a first encounter also buffers a new_album diary line (W1.14).

DiaryActions (game/core/actions/DiaryActions.gd, rules in DiaryRules.gd, data in assets/data/diary.json — 9 templates, keep 30; W1.14):
- State: profile/diary = Array of {day, key, args} (the closed lines, at most 30, oldest cut); profile/diary_day = the same shape, today's buffer ({} or missing = today has nothing yet). DiaryActions.gd is the only file that names these paths.
- diary_note {key, args}: key must be one of diary.json's events (bad_key), args a Dictionary (bad_args). Writes ONLY the buffer: a new day or a strictly higher priority replaces it, the same key merges by the template's merge (count: n sums; count_max_kg: n sums, kg max and its fish kept — AC-08.1), anything else returns stored: false and writes nothing. Never touches profile/diary.
- diary_write {}: the 6:00 rollover (WorldPulse._on_new_day). The buffer of a PAST day becomes one history line (put profile/diary, put profile/diary_day {}); today's buffer waits, an empty day adds nothing (added: false — AC-08.2), a second call the same morning adds nothing. Days with no line simply have none.

BaseActions (game/core/actions/BaseActions.gd, rules in BaseRules.gd + CraftRules.gd, data in assets/data/base.json — 5 levels — and assets/data/crafts.json — the workshop's recipes; US-11 R2-G1, US-12 R2-G2):
- State: profile/base = {level: int, built_day: int}; missing or wrong-typed counts as level 0 (no base). Never taken from params. BaseActions is registered by LocalService.setup(), so every service (the game and every test) has it — no scene wiring needed.
- base_upgrade {}: builds the next level; the target is ALWAYS the saved level + 1 and the price comes ONLY from base.json via BaseRules.cost (a re-balance edits data, not code). A "level" param is tolerated only when it repeats the state's own next level; anything else is refused (bad_level — E2: a forged level:99 changes nothing). Events: spend xu + spend each material + put profile/base {level, built_day: svc.day()} + a toast. Errors: max_level (already at the top), bad_level, cannot_afford with "missing": ["xu"?, material id...] naming what the player lacks (AC-11.3). The refusal writes nothing; the service's atomic apply does the rest.
- base_craft {id}: runs the workshop recipe crafts.json names. CraftRules.can_craft(state, id) is the single gate — the recipe row, its material amounts, the result item and the yield all come from the table, never from params; a forged or unknown id is bad_recipe. The workshop opens at crafts.json's workshop_level (AC-12.1) and a recipe may ask for a higher base: below that need the error is locked. Materials are checked against profile/materials and a short one is no_materials with "missing": [material id...] (AC-12.3). The product must land in the bag: when Inventory.space_for(result, n) comes up short the error is bag_full — checked BEFORE anything is spent, so a craft never half-lands in the mailbox (AR2); without an inventory the generic grant's mailbox fallback applies. Events: spend each material + grant item + put profile/crafts = {made: {recipe id: count}} (the ledger CraftRules.after_craft builds, preserving every other key of the object — G4's display pointer will live there too) + a toast. Every refusal writes nothing; the service's atomic apply does the rest. State: profile/crafts = {made: {recipe id: count}}, missing or wrong-typed reads as never-made.

World memory (systemic pass 2026-10-28; rules in EcologyRules.gd / QuestRules.gd, handlers in WorldActions.gd / QuestActions.gd):
- State: world/day (core day world_new_day last ran), world/zones/<enemy zone id> = {pop, wary, over} (pop in permille of the zone's authored count, FLOOR 250 .. GROW_TO 1300; wary 0..1000; over = days in a row at or above OVERRUN_AT), world/deeds/<deed key> (lifetime counters). The same deed keys count today under daily/counters/. "world/" is in LocalService.WRITABLE; old saves get the empty layout from CoreState.default_data.
- world_subdue {zone, kind}: kind must be the zone's own type (errors no_zone, wrong_kind). Puts the zone after EcologyRules.after_subdue and re-reads every quest's state steps against it (QuestActions.recheck), so a situation is settled by the same request.
- world_new_day {}: once per core day (a second call returns no events). Every zone regrows (after_day, up to 7 missed days), the kinds the active quests need are kept at DEMAND_FLOOR at least, and (once nm_4 is done) at most one overrun pest zone (EcologyRules.PESTS, over >= OVERRUN_DAYS, no active record, none in the last SITUATION_GAP days) puts quests/su_<zone> = {s: "active", step, n, day, zone, kind} (picked with SeededRng ["situation", seed, day]) and a toast.
- witness {deed, seen}: deed in WorldActions.DEEDS (rescue, pest, vandal); seen = how many villagers had a line of sight (the scene counts them). Moves profile/reputation by the deed's step within -20..100 and its daily cap (daily/counters/rep_<deed>). seen <= 0: nothing.
- quest_event also keeps the deed ledger: a subdue of a kind EnemyTypes knows (tag letters/digits/_ only) adds daily/counters/<QuestRules.deed_key> and world/deeds/<key>, whether or not a quest wanted it.
- quest_repair {}: drops an active quest whose def is gone, finishes one whose step index is past its steps, hands back a deliver item the quest itself gave (on_accept) when the bag lost it, then re-checks state steps. The scene sends it after world_new_day each new_day.
- Quest steps: "state" {path, op (>=, <=, ==, !=), value, fallback?, target?} passes when the state holds (at entry or on any event). Any step may list "any": [alternatives] (each a step-shaped matcher with its own n). subdue may list "kinds". Prior credit: a subdue step of a daily quest counts today's deeds when it comes up ("credit": "today" | "ever" | "none"; once quests default to none; a tagged step counts only its tag).
- Situation defs are made from their records (EcologyRules.situation_def, merged by QuestRules.defs like the board postings): giver bang_tin, repeat once, one state step "world/zones/<zone>/pop <= CALM_AT", abandonable. A situation settled today (done_day == today) counts as a village job for the intro's nhan_viec / xong_viec_bang_tin.
