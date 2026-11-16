extends SceneTree
## W1.3 buoc 4: ha mau 5 file .res texture runtime-load, GIU NGUYEN duong dan.
## WorldStreamer.gd + Realism.gd load tai cho -> giu nguyen kieu resource
## (Texture2DArray o Realism.gd:19; terrain_*.res kiem tra theo loai that luc chay).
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

func _resize(img: Image, lim: int) -> bool:
	var longest: int = maxi(img.get_size().x, img.get_size().y)
	if longest <= lim:
		return false
	var scale := float(lim) / float(longest)
	img.resize(int(img.get_size().x * scale), int(img.get_size().y * scale), Image.INTERPOLATE_LANCZOS)
	return true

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
		var lim: int = maxes[FILES[path]]
		var src := FileAccess.get_file_as_bytes(path)
		before += src.size()
		var res: Resource = load(path)
		if res is TextureLayered:
			var n: int = res.get_layers()
			var probe: Image = res.get_layer_data(0)
			if probe == null:
				# Headless dummy renderer khong luu data texture array -> chay windowed.
				print(path, " TextureLayered x", n, " HEADLESS_NULL_LAYER (chay windowed de xu ly)")
				if apply:
					push_error("STEP4 headless khong doc duoc layer " + path)
					quit(2)
					return
				continue
			var size: Vector2i = probe.get_size()
			print(path, " TextureLayered x", n, " ", size, " -> max ", lim)
			if apply:
				var imgs: Array[Image] = []
				for i in n:
					var img: Image = res.get_layer_data(i)
					if img == null:
						push_error("STEP4 layer " + str(i) + " null " + path)
						quit(2)
						return
					_resize(img, lim)
					imgs.append(img)
				var arr := Texture2DArray.new()
				if arr.create_from_images(imgs) != OK:
					push_error("STEP4 create_from_images fail " + path)
					quit(1)
					return
				if ResourceSaver.save(arr, path) != OK:
					push_error("STEP4 save fail " + path)
					quit(1)
					return
		elif res is Texture2D:
			var img2: Image = res.get_image()
			print(path, " Texture2D ", img2.get_size(), " -> max ", lim)
			if apply:
				_resize(img2, lim)
				var nt := ImageTexture.create_from_image(img2)
				if ResourceSaver.save(nt, path) != OK:
					push_error("STEP4 save fail " + path)
					quit(1)
					return
		else:
			push_error("STEP4 unknown type " + path)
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
