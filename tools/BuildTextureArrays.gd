extends SceneTree
# Packs assets/textures/src/layer_* PNGs (from tools/gen_textures.py) into two
# VRAM-compressed Texture2DArray resources used by the realism surface shader.
# Usage: godot --path . --script res://tools/BuildTextureArrays.gd

const SRC := "res://assets/textures/src/"
const OUT := "res://assets/textures/"


func _initialize() -> void:
	var meta: Array = JSON.parse_string(FileAccess.get_file_as_string(SRC + "layers.json"))
	for kind in ["albedo", "pack"]:
		var images: Array[Image] = []
		for layer in meta:
			var path := ProjectSettings.globalize_path("%slayer_%02d_%s_%s.png" % [SRC, int(layer.index), layer.name, kind])
			var image := Image.load_from_file(path)
			if image == null:
				push_error("Missing " + path)
				quit(1)
				return
			image.convert(Image.FORMAT_RGBA8)
			image.generate_mipmaps()
			var source := Image.COMPRESS_SOURCE_SRGB if kind == "albedo" else Image.COMPRESS_SOURCE_GENERIC
			var err := image.compress(Image.COMPRESS_BPTC, source)
			if err != OK:
				err = image.compress(Image.COMPRESS_S3TC, source)
			if err != OK:
				push_warning("Compression failed, storing uncompressed: " + path)
			images.append(image)
		var array := Texture2DArray.new()
		var err := array.create_from_images(images)
		if err != OK:
			push_error("create_from_images failed for " + kind)
			quit(1)
			return
		var out_path := OUT + "realism_%s.res" % kind
		ResourceSaver.save(array, out_path, ResourceSaver.FLAG_COMPRESS)
		print("saved ", out_path, " format=", images[0].get_format(), " layers=", images.size())
	quit()
