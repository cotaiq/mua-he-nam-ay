extends RefCounted
# Item table (spec A2). price = base price in xu; restore = food effect.

const DATA := {
	"ca_ro": {"name": "Cá rô", "stack": 20, "price": 8, "kind": "fish", "desc": "Cá rô đồng, nhỏ mà chắc thịt."},
	"ca_diec": {"name": "Cá diếc", "stack": 20, "price": 10, "kind": "fish", "desc": "Cá diếc ao làng."},
	"ca_tre": {"name": "Cá trê", "stack": 20, "price": 18, "kind": "fish", "desc": "Cá trê hay kiếm ăn ban đêm."},
	"ca_chep": {"name": "Cá chép", "stack": 10, "price": 30, "kind": "fish", "desc": "Cá chép vảy vàng."},
	"ca_loc": {"name": "Cá lóc", "stack": 10, "price": 40, "kind": "fish", "desc": "Cá lóc to, khó câu."},
	"ca_bong": {"name": "Cá bống", "stack": 20, "price": 12, "kind": "fish", "desc": "Cá bống nhỏ, núp hang đất bờ kênh."},
	"ca_thia": {"name": "Cá thia", "stack": 20, "price": 14, "kind": "fish", "desc": "Cá thia lấm tấm vảy bạc."},
	"ca_linh": {"name": "Cá linh", "stack": 20, "price": 16, "kind": "fish", "desc": "Cá linh mình thon, nổi lúc nước đứng."},
	"lua": {"name": "Lúa", "stack": 50, "price": 6, "kind": "crop", "desc": "Bó lúa chín vàng."},
	"rau_muong": {"name": "Rau muống", "stack": 30, "price": 4, "kind": "crop", "desc": "Rau muống tươi."},
	"cai": {"name": "Cải", "stack": 30, "price": 6, "kind": "crop", "desc": "Cải xanh."},
	"bi_ngo": {"name": "Bí ngô", "stack": 10, "price": 15, "kind": "crop", "desc": "Quả bí ngô tròn."},
	"xoai": {"name": "Xoài", "stack": 20, "price": 5, "kind": "fruit", "desc": "Xoài hái trên cây trong làng.", "restore": {"hp": 8, "chi": 15}},
	"hat_lua": {"name": "Hạt lúa giống", "stack": 30, "price": 3, "kind": "seed", "desc": "Gieo ở thửa ruộng."},
	"hat_rau_muong": {"name": "Hạt rau muống", "stack": 30, "price": 2, "kind": "seed", "desc": "Gieo ở luống rau."},
	"hat_cai": {"name": "Hạt cải", "stack": 30, "price": 3, "kind": "seed", "desc": "Gieo ở luống rau."},
	"hat_bi_ngo": {"name": "Hạt bí ngô", "stack": 30, "price": 5, "kind": "seed", "desc": "Gieo ở luống rau."},
	"banh_mi": {"name": "Bánh mì", "stack": 10, "price": 6, "kind": "food", "desc": "Hồi 30 máu.", "restore": {"hp": 30}},
	"che": {"name": "Chè đậu", "stack": 10, "price": 5, "kind": "food", "desc": "Hồi 40 thể lực.", "restore": {"stamina": 40}},
	"nuoc_mia": {"name": "Nước mía", "stack": 10, "price": 4, "kind": "food", "desc": "Hồi 25 nội lực.", "restore": {"chi": 25}},
	"keo_lac": {"name": "Kẹo lạc", "stack": 20, "price": 2, "kind": "food", "desc": "Hồi 10 máu, 10 thể lực.", "restore": {"hp": 10, "stamina": 10}},
	"can_cau": {"name": "Cần câu", "stack": 1, "price": 45, "kind": "tool", "desc": "Câu cá ở ao, kênh, suối."},
	"cung": {"name": "Cung tre", "stack": 1, "price": 80, "kind": "tool", "desc": "Giữ chuột phải để giương, chuột trái để bắn."},
	"cung_sung": {"name": "Cung sừng", "stack": 1, "price": 0, "kind": "tool", "sellable": false, "keep": true, "desc": "Phần thưởng vàng cả bốn bài ở Bãi tập cung: kéo nhanh hơn, tên bay xa hơn. Giữ chuột phải để giương, chuột trái để bắn."},
	"sung_son": {"name": "Súng sơn", "stack": 1, "price": 0, "kind": "tool", "sellable": false, "keep": true, "desc": "Marker paintball chú trọng tài cho mượn trong trận. Chuột phải ngắm, chuột trái bắn, R nạp đạn ở trại."},
	"cuoc": {"name": "Cái cuốc", "stack": 1, "price": 35, "kind": "tool", "desc": "Cuốc đất để gieo trồng."},
	"binh_tuoi": {"name": "Bình tưới", "stack": 1, "price": 25, "kind": "tool", "desc": "Tưới luống rau, thửa lúa."},
	"den_pin": {"name": "Đèn pin", "stack": 1, "price": 30, "kind": "tool", "desc": "Cầm trên tay, bấm F để bật hay tắt. Vào hang tối phải có nó."},
	"chia_van_nang": {"name": "Chìa vạn năng", "stack": 3, "price": 150, "kind": "tool", "desc": "Mở ngay một hòm Thường hoặc Tốt."},
	"kiem_go": {"name": "Kiếm gỗ", "stack": 1, "price": 60, "kind": "tool", "desc": "Kiếm gỗ gụ đẽo tay. Đánh mạnh hơn gậy, nối đòn nhanh. Cầm lên rồi nhấn Q."},
	"gay_tam_vong": {"name": "Gậy tầm vông", "stack": 1, "price": 55, "kind": "tool", "desc": "Cây tầm vông dài gần hai mét: quét rộng, với xa, nhưng tốn sức."},
	"na_cao_su": {"name": "Ná cao su", "stack": 1, "price": 40, "kind": "tool", "desc": "Chạc ổi và dây chun. Cầm lên, nhấn Q để bắn đạn sỏi."},
	"quat_ba_tieu": {"name": "Quạt Ba Tiêu", "stack": 1, "price": 0, "kind": "tool", "sellable": false, "keep": true, "desc": "Chiếc quạt lá chuối khổng lồ trong bí kíp hang động. Cầm lên, nhấn Q: cơn lốc nhấc kẻ gian và thú dữ bay lên, rơi xuống choáng váng."},
	"soi": {"name": "Đạn sỏi", "stack": 60, "price": 1, "kind": "ammo", "desc": "Viên sỏi tròn nhặt ở bờ sông, bắn bằng ná cao su."},
	"mui_ten": {"name": "Mũi tên", "stack": 40, "price": 2, "kind": "ammo", "desc": "Bắn bằng cung tre."},
	"moi_giun": {"name": "Mồi giun", "stack": 40, "price": 1, "kind": "ammo", "desc": "Mồi câu cá."},
	"long_chim": {"name": "Lông chim", "stack": 40, "price": 6, "kind": "material", "desc": "Bán ở tạp hóa."},
	"vo": {"name": "Vở học sinh", "stack": 10, "price": 5, "kind": "school", "desc": "Vở ô li."},
	"but": {"name": "Bút mực", "stack": 10, "price": 4, "kind": "school", "desc": "Bút mực tím."},
	"linh_chi": {"name": "Linh chi", "stack": 10, "price": 60, "kind": "herb", "desc": "Nấm linh chi mọc trên vách đá cao, quý và hiếm."},
	"lan_rung": {"name": "Lan rừng", "stack": 10, "price": 45, "kind": "herb", "desc": "Phong lan rừng tím trắng, hái trên vách núi."},
	"khan_quang": {"name": "Khăn quàng", "stack": 1, "price": 0, "kind": "cosmetic", "desc": "Chiếc khăn quàng Mẹ tự tay đan cho con."},
	"manh_ban_do": {"name": "Mảnh bản đồ", "stack": 3, "price": 0, "kind": "quest", "sellable": false, "desc": "Mảnh giấy cũ vẽ đường tới một rương báu. Mũi tên trên màn hình chỉ hướng."},
	"manh_thu": {"name": "Mảnh thư rách", "stack": 3, "price": 0, "kind": "quest", "sellable": false, "desc": "Mảnh thư cũ nét mực tím đã nhạt, gió mưa làm rách. Ghép đủ ba mảnh mới đọc được."},
	"ngoc_gieng": {"name": "Ngọc bích cổ", "stack": 1, "price": 0, "kind": "quest", "sellable": false, "keep": true, "desc": "Viên ngọc xanh thẫm kéo lên từ đáy giếng cổ dinh thự, còn dính rêu. Mang đến cho ông trưởng thôn."},
	"gia_pha_cu": {"name": "Gia phả cũ", "stack": 1, "price": 0, "kind": "quest", "sellable": false, "keep": true, "desc": "Cuốn sổ bìa vải mục của nhà Bá hộ, ghi chuyện viên ngọc và người hầu tên Sen."},
	"mu_coi": {"name": "Mũ cối", "stack": 1, "price": 0, "kind": "cosmetic", "sellable": false, "desc": "Chiếc mũ cối cũ trong rương báu cuối cùng. Đội lên trông thật oai."},
	"nanh_soi": {"name": "Nanh sói", "stack": 10, "price": 60, "kind": "material", "desc": "Nanh dài của Sói đầu đàn trong Hang Dơi. Tạp hóa Cô Lan mua lại."},
	"da_soi": {"name": "Da sói", "stack": 5, "price": 90, "kind": "material", "desc": "Tấm da xám dày của Sói đầu đàn. Tạp hóa Cô Lan mua lại."},
	"tinh_hon": {"name": "Tinh hồn", "stack": 30, "price": 12, "kind": "material", "desc": "Đốm sáng xanh lạnh còn lại khi Hồn ma tan biến. Tạp hóa Cô Lan mua lấy làm bùa."},
	"thu": {"name": "Lá thư", "stack": 1, "price": 0, "kind": "quest", "sellable": false, "desc": "Thư nhờ đưa tận tay, không bán được."},
	"rac": {"name": "Túi rác", "stack": 10, "price": 0, "kind": "quest", "sellable": false, "desc": "Rác nhặt ở bờ suối, mang về trạm kiểm lâm."},
	"cua": {"name": "Cua biển", "stack": 20, "price": 14, "kind": "food", "desc": "Cua bắt ở bãi biển. Luộc lên ăn hồi 20 máu.", "restore": {"hp": 20}},
	"da_cao": {"name": "Da cáo", "stack": 10, "price": 40, "kind": "material", "desc": "Tấm da cáo đỏ mượt. Tạp hóa Cô Lan mua lại."},
	"gac_nai": {"name": "Gạc nai", "stack": 5, "price": 70, "kind": "material", "desc": "Chiếc gạc nai rụng lại khi nai húc bỏ chạy. Tạp hóa Cô Lan mua lại."},
	"vo_cay": {"name": "Vỏ cây già", "stack": 10, "price": 45, "kind": "material", "desc": "Mảnh vỏ khô người cây để lại khi rút vào rừng. Tạp hóa Cô Lan mua lại."},
	"nanh_heo": {"name": "Nanh lợn lòi", "stack": 10, "price": 55, "kind": "material", "desc": "Chiếc nanh cũ rụng khi lợn lòi bỏ chạy. Tạp hóa Cô Lan mua lại."},
	"da_bo": {"name": "Da bò rừng", "stack": 5, "price": 85, "kind": "material", "desc": "Tấm da dày của Bò rừng thả ở bờ ruộng. Tạp hóa Cô Lan mua lại."},
	"da_gau": {"name": "Da gấu", "stack": 3, "price": 150, "kind": "material", "desc": "Tấm da đen bóng của Gấu ngựa trong rừng sâu. Tạp hóa Cô Lan mua lại."},
	"canh_hoa": {"name": "Cánh hoa rừng", "stack": 20, "price": 28, "kind": "material", "desc": "Cánh hoa dày rơi xuống khi hoa ăn thịt cụp lại. Tạp hóa Cô Lan mua lại."},
	"vo_so": {"name": "Vỏ sò", "stack": 30, "price": 3, "kind": "material", "desc": "Vỏ sò nhặt trên bãi biển."},
}


# A one-time reward that cannot be thrown away (the bag's "Vứt 1" is off for it):
# {"keep": true}. It is also never sold (sellable false).
static func keeps(id: String) -> bool:
	return bool(DATA.get(id, {}).get("keep", false))


static func has(id: String) -> bool:
	return DATA.has(id)


static func name_of(id: String) -> String:
	return str(DATA[id].name) if DATA.has(id) else id
