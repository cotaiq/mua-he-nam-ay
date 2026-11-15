extends SceneTree
## W1.3 buoc 4: ha mau 5 file .res texture runtime-load, GIU NGUYEN duong dan.
## WorldStreamer.gd + Realism.gd load tai cho -> thay ImageTexture cung hoat dong.
## Khong doi code. Chi doi noi dung pixel nho lai.
##
## Inspect: godot --headless --path . --script res://tools/asset_opt/step4_downsample_res.gd
## Apply:   ... -- --apply --terrain=2048 --realism=1024

const FILES := {
	"res://assets/world/terrain_albedo.res": "terrain",
	"res://assets/world/terrain_normal.res": "terrain",
	"res://assets/world/terrain_orm.res": "terrain",
	"res://assets/textures/realism_albedo.res": "realism",
	"res://assets/textures/realism_pack.res": "realism",
}

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var apply := args.has("--apply")
	var maxes := {"terrain": 2048, "realism": 1024}
	for a in args:
		if a.begins_with("--terrain="):
			maxes["terrain"] = int(a.split("=")[1])
		if a.begins_with("--realism="):
			maxes["realism"] = int(a.split("=")[1])
	var before := 0
	var after := 0
	for path: String in FILES:
		var src := FileAccess.get_file_as_bytes(path)
		before += src.size()
		var tex: Texture2D = load(path)
		var img: Image = tex.get_image()
		var lim: int = maxes[FILES[path]]
		var longest: int = maxi(img.get_size().x, img.get_size().y)
		print(path, " ", img.get_size(), " -> max ", lim)
		if apply and longest > lim:
			var scale := float(lim) / float(longest)
			img.resize(int(img.get_size().x * scale), int(img.get_size().y * scale), Image.INTERPOLATE_LANCZOS)
			var nt := ImageTexture.create_from_image(img)
			var err := ResourceSaver.save(nt, path)
			if err != OK:
				push_error("STEP4 save fail " + path)
				quit(1)
				return
		if apply:
			after += FileAccess.get_file_as_bytes(path).size()
	if apply:
		print("STEP4 bytes before=", before, " after=", after)
		print("STEP4 APPLY DONE")
	else:
		print("STEP4 INSPECT DONE")
	quit(0)
