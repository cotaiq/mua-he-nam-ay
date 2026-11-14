extends RefCounted
## Illustrated category glyphs for bag slots; names remain in the tooltip.

const ART := {
	"fish": '<path d="M10 24C19 7 37 10 43 24c-6 14-24 17-33 0L3 15v18Z" fill="#75a5b5"/><path d="m24 13 5-8 6 9M24 35l5 7 6-8" fill="#54778b"/><circle cx="36" cy="21" r="2" fill="#241b15"/>',
	"food": '<path d="M8 35V21C2 13 9 6 17 10c4-6 14-6 18 0 8-4 15 4 8 11v14Z" fill="#d7aa63"/><path d="M13 31V20c-5-4-1-7 4-5 7-5 10-5 17 0 5-2 9 1 4 5v11Z" fill="#f0d5a0"/>',
	"seed": '<path d="M15 24h22l-3 18H13Z" fill="#b09261"/><path d="M23 28V13C10 15 7 8 8 5c12-2 16 2 15 8 0-8 8-12 17-11 0 10-8 14-17 11" fill="#7cad69"/><path d="M14 34h21" stroke="#f1d7a7" stroke-width="2"/>',
	"tool": '<path d="m10 40 4 3 23-28-4-4Z" fill="#ad7a47"/><path d="M14 8 28 2l12 10-6 8-8-7-11 3Z" fill="#969fa0"/><path d="m19 7 8-3 8 7" fill="none" stroke="#dae0d5" stroke-width="2"/>',
	"bow": '<path d="M9 5c34 0 34 38 0 38" fill="none" stroke="#c89d61" stroke-width="4"/><path d="m9 5 9 19-9 19M6 24h36" fill="none" stroke="#ece0c2" stroke-width="1.5"/><path d="m35 19 10 5-10 5Z" fill="#bcc4c1"/>',
	"ammo": '<path d="m7 41 31-31" stroke="#cba977" stroke-width="4"/><path d="m28 7 14-4-4 14Z" fill="#b6bec0"/><path d="m5 28 11 4-1 11-8-3Z" fill="#b77558"/>',
	"material": '<path d="m6 26 9-15 6 25 8-33 14 27-19 13Z" fill="#73a8c1"/><path d="m24 43 5-40 14 27Z" fill="#4582a0"/><path d="m15 11 6 25-15-10Z" fill="#add2da"/>',
	"fruit": '<path d="M24 14c-17-8-23 7-16 21 7 13 14 8 17 6 8 4 14 1 17-9 4-17-4-25-18-18Z" fill="#bd6650"/><path d="M24 15V7" stroke="#785a32" stroke-width="3"/><path d="M24 8C25 1 37 0 39 4c-3 5-9 7-15 4" fill="#80a266"/><path d="M12 20c-3 6-2 10 1 14" fill="none" stroke="#e7ad85" stroke-width="3"/>',
	"school": '<path d="M7 7h32v35H7Z" fill="#82624a"/><path d="M12 5h29v34H12Z" fill="#e2d1a7"/><path d="M19 14h16M19 21h16M19 28h11" stroke="#8e7a59" stroke-width="2"/><path d="M12 5v34" stroke="#654b39" stroke-width="4"/>',
}
static var cache := {}

static func texture(kind: String, item_id: String = "") -> Texture2D:
	var key := "bow" if item_id in ["cung", "cung_sung"] else kind
	if kind in ["crop", "herb"]:
		key = "seed"
	if not ART.has(key):
		key = "school"
	if cache.has(key):
		return cache[key]
	var image := Image.new()
	image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48"><g stroke="#2f241c" stroke-width="1.5" stroke-linejoin="round">%s</g></svg>' % ART[key], 3.0)
	image.generate_mipmaps()
	cache[key] = ImageTexture.create_from_image(image)
	return cache[key]
