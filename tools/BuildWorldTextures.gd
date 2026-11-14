extends SceneTree
# Packs the Task 3 CC0 terrain textures (assets/thirdparty/polyhaven,
# assets/thirdparty/ambientcg) into three VRAM-compressed Texture2DArray
# resources for res://shaders/world_terrain.gdshader, in the layer order from
# the terrain material contract (task-3-brief.md):
#   0 grass, 1 dirt, 2 rock, 3 sand dry, 4 sand wet, 5 paddy mud, 6 asphalt,
#   7 dirt road, 8 forest floor, 9 cliff rock 2, 10 gravel
#
# Usage: godot --path . --script res://tools/BuildWorldTextures.gd
# Needs a GPU for BPTC/S3TC compression and to serialize the compressed
# Texture2DArray layers -- like BuildTextureArrays.gd, do NOT run with
# --headless (ResourceSaver silently writes near-empty .res files without a
# rendering device). Use --position -4000,-4000 to keep the window offscreen.

const PH := "res://assets/thirdparty/polyhaven/textures/"
const ACG := "res://assets/thirdparty/ambientcg/textures/"
const OUT := "res://assets/world/"
const SIZE := 2048

# name, diffuse, normal(nor_gl), rough, ao, disp(height for the ORM blue channel)
const LAYERS := [
	{"name": "grass", "diffuse": PH + "leafy_grass/leafy_grass_2k_diffuse.jpg", "normal": PH + "leafy_grass/leafy_grass_2k_normal.jpg", "rough": PH + "leafy_grass/leafy_grass_2k_rough.jpg", "ao": PH + "leafy_grass/leafy_grass_2k_ao.jpg", "disp": PH + "leafy_grass/leafy_grass_2k_disp.jpg"},
	{"name": "dirt", "diffuse": PH + "dirt_floor/dirt_floor_2k_diffuse.jpg", "normal": PH + "dirt_floor/dirt_floor_2k_normal.jpg", "rough": PH + "dirt_floor/dirt_floor_2k_rough.jpg", "ao": PH + "dirt_floor/dirt_floor_2k_ao.jpg", "disp": PH + "dirt_floor/dirt_floor_2k_disp.jpg"},
	{"name": "rock", "diffuse": PH + "marble_cliff_05/marble_cliff_05_2k_diffuse.jpg", "normal": PH + "marble_cliff_05/marble_cliff_05_2k_normal.jpg", "rough": PH + "marble_cliff_05/marble_cliff_05_2k_rough.jpg", "ao": PH + "marble_cliff_05/marble_cliff_05_2k_ao.jpg", "disp": PH + "marble_cliff_05/marble_cliff_05_2k_disp.jpg"},
	{"name": "sand_dry", "diffuse": PH + "aerial_sand/aerial_sand_2k_diffuse.jpg", "normal": PH + "aerial_sand/aerial_sand_2k_normal.jpg", "rough": PH + "aerial_sand/aerial_sand_2k_rough.jpg", "ao": PH + "aerial_sand/aerial_sand_2k_ao.jpg", "disp": PH + "aerial_sand/aerial_sand_2k_disp.jpg"},
	{"name": "sand_wet", "diffuse": PH + "damp_beach_sand/damp_beach_sand_2k_diffuse.jpg", "normal": PH + "damp_beach_sand/damp_beach_sand_2k_normal.jpg", "rough": PH + "damp_beach_sand/damp_beach_sand_2k_rough.jpg", "ao": PH + "damp_beach_sand/damp_beach_sand_2k_ao.jpg", "disp": PH + "damp_beach_sand/damp_beach_sand_2k_disp.jpg"},
	{"name": "paddy_mud", "diffuse": PH + "brown_mud_02/brown_mud_02_2k_diffuse.jpg", "normal": PH + "brown_mud_02/brown_mud_02_2k_normal.jpg", "rough": PH + "brown_mud_02/brown_mud_02_2k_rough.jpg", "ao": PH + "brown_mud_02/brown_mud_02_2k_ao.jpg", "disp": PH + "brown_mud_02/brown_mud_02_2k_disp.jpg"},
	{"name": "asphalt", "diffuse": PH + "asphalt_02/asphalt_02_2k_diffuse.jpg", "normal": PH + "asphalt_02/asphalt_02_2k_normal.jpg", "rough": PH + "asphalt_02/asphalt_02_2k_rough.jpg", "ao": PH + "asphalt_02/asphalt_02_2k_ao.jpg", "disp": PH + "asphalt_02/asphalt_02_2k_disp.jpg"},
	{"name": "dirt_road", "diffuse": PH + "red_dirt_mud_01/red_dirt_mud_01_2k_diffuse.jpg", "normal": PH + "red_dirt_mud_01/red_dirt_mud_01_2k_normal.jpg", "rough": PH + "red_dirt_mud_01/red_dirt_mud_01_2k_rough.jpg", "ao": PH + "red_dirt_mud_01/red_dirt_mud_01_2k_ao.jpg", "disp": PH + "red_dirt_mud_01/red_dirt_mud_01_2k_disp.jpg"},
	{"name": "forest_floor", "diffuse": PH + "forrest_ground_01/forrest_ground_01_2k_diffuse.jpg", "normal": PH + "forrest_ground_01/forrest_ground_01_2k_normal.jpg", "rough": PH + "forrest_ground_01/forrest_ground_01_2k_rough.jpg", "ao": PH + "forrest_ground_01/forrest_ground_01_2k_ao.jpg", "disp": PH + "forrest_ground_01/forrest_ground_01_2k_disp.jpg"},
	{"name": "cliff_rock_2", "diffuse": ACG + "Rock062/Rock062_2K-JPG_Color.jpg", "normal": ACG + "Rock062/Rock062_2K-JPG_NormalGL.jpg", "rough": ACG + "Rock062/Rock062_2K-JPG_Roughness.jpg", "ao": ACG + "Rock062/Rock062_2K-JPG_AmbientOcclusion.jpg", "disp": ACG + "Rock062/Rock062_2K-JPG_Displacement.jpg"},
	{"name": "gravel", "diffuse": PH + "bicolour_gravel/bicolour_gravel_2k_diffuse.jpg", "normal": PH + "bicolour_gravel/bicolour_gravel_2k_normal.jpg", "rough": PH + "bicolour_gravel/bicolour_gravel_2k_rough.jpg", "ao": PH + "bicolour_gravel/bicolour_gravel_2k_ao.jpg", "disp": PH + "bicolour_gravel/bicolour_gravel_2k_disp.jpg"},
]


func _load(path: String, source: int) -> Image:
	var global_path := ProjectSettings.globalize_path(path)
	var image := Image.load_from_file(global_path)
	if image == null:
		push_error("Missing " + global_path)
		quit(1)
		return null
	if image.get_width() != SIZE or image.get_height() != SIZE:
		image.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	image.convert(Image.FORMAT_RGBA8)
	return image


func _compress(image: Image, source: int) -> void:
	image.generate_mipmaps()
	var err := image.compress(Image.COMPRESS_BPTC, source)
	if err != OK:
		err = image.compress(Image.COMPRESS_S3TC, source)
	if err != OK:
		push_warning("Compression failed, storing uncompressed")


func _save_array(images: Array[Image], name: String) -> void:
	var array := Texture2DArray.new()
	var err := array.create_from_images(images)
	if err != OK:
		push_error("create_from_images failed for " + name)
		quit(1)
		return
	var out_path := OUT + "terrain_%s.res" % name
	ResourceSaver.save(array, out_path, ResourceSaver.FLAG_COMPRESS)
	print("saved ", out_path, " format=", images[0].get_format(), " layers=", images.size())


func _initialize() -> void:
	var albedo_images: Array[Image] = []
	var normal_images: Array[Image] = []
	var orm_images: Array[Image] = []

	for layer in LAYERS:
		# ---- albedo (sRGB)
		var albedo := _load(layer.diffuse, Image.COMPRESS_SOURCE_SRGB)
		_compress(albedo, Image.COMPRESS_SOURCE_SRGB)
		albedo_images.append(albedo)

		# ---- normal (linear, already OpenGL/+Y convention: nor_gl / NormalGL)
		var normal := _load(layer.normal, Image.COMPRESS_SOURCE_NORMAL)
		_compress(normal, Image.COMPRESS_SOURCE_NORMAL)
		normal_images.append(normal)

		# ---- ORM: R = AO, G = roughness, B = height (for the shader's
		# height-blend between layers), A unused (1.0)
		var ao_img := _load(layer.ao, Image.COMPRESS_SOURCE_GENERIC)
		var rough_img := _load(layer.rough, Image.COMPRESS_SOURCE_GENERIC)
		var disp_img := _load(layer.disp, Image.COMPRESS_SOURCE_GENERIC)
		var ao_bytes := ao_img.get_data()
		var rough_bytes := rough_img.get_data()
		var disp_bytes := disp_img.get_data()
		var n := SIZE * SIZE
		var orm_bytes := PackedByteArray()
		orm_bytes.resize(n * 4)
		for i in range(n):
			var o := i * 4
			orm_bytes[o] = ao_bytes[o]        # R = AO
			orm_bytes[o + 1] = rough_bytes[o] # G = roughness
			orm_bytes[o + 2] = disp_bytes[o]  # B = height (for the shader's height-blend)
			orm_bytes[o + 3] = 255
		var orm := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, orm_bytes)
		_compress(orm, Image.COMPRESS_SOURCE_GENERIC)
		orm_images.append(orm)
		print("packed layer ", layer.name)

	_save_array(albedo_images, "albedo")
	_save_array(normal_images, "normal")
	_save_array(orm_images, "orm")
	quit()
