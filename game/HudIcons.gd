extends RefCounted
# game/HudIcons.gd — the HUD's small procedural icon set (wave 4 HUD
# redesign). Each icon is a hand-written 24×24 SVG string rasterised at
# runtime with Image.load_svg_from_string (no import step, no downloads) and
# cached per (name, pixel size). Mipmaps keep them crisp when canvas_items
# stretch scales the 1280×720 HUD up to 1080p and beyond.

const W := "#ffffff"
const GOLD := "#e9c77b"

const BODY := {
	# location panel
	"sun": '<circle cx="12" cy="12" r="4.6" fill="#f6c04a"/><path d="M12 1.8v3M12 19.2v3M4.8 4.8l2.1 2.1M17.1 17.1l2.1 2.1M1.8 12h3M19.2 12h3M4.8 19.2l2.1-2.1M17.1 6.9l2.1-2.1" stroke="#f6c04a" stroke-width="2.1" stroke-linecap="round"/>',
	"moon": '<path d="M20.4 14.6A8.6 8.6 0 1 1 9.4 3.6a6.9 6.9 0 0 0 11 11z" fill="#dfe6f5"/>',
	# vitals
	"heart": '<path d="M12 21.2s-7.6-4.6-9.4-9.3C1.3 8.4 3.4 4.3 7.3 4.3c2 0 3.5 1.1 4.7 2.8 1.2-1.7 2.7-2.8 4.7-2.8 3.9 0 6 4.1 4.7 7.6-1.8 4.7-9.4 9.3-9.4 9.3z" fill="#ef4a3f"/>',
	"heart_w": '<path d="M12 21.2s-7.6-4.6-9.4-9.3C1.3 8.4 3.4 4.3 7.3 4.3c2 0 3.5 1.1 4.7 2.8 1.2-1.7 2.7-2.8 4.7-2.8 3.9 0 6 4.1 4.7 7.6-1.8 4.7-9.4 9.3-9.4 9.3z" fill="#ffffff"/>',
	"bolt": '<path d="M14 1.5 4.2 13.6h6.6L9.6 22.5l10.2-12.4h-6.7z" fill="#f4cc4c"/>',
	"drop": '<path d="M12 2.2s-6.8 7.4-6.8 12.4a6.8 6.8 0 0 0 13.6 0C18.8 9.6 12 2.2 12 2.2z" fill="#4fa6f7"/>',
	"coin": '<circle cx="12" cy="12" r="10" fill="#d8a23a"/><circle cx="12" cy="12" r="10" fill="none" stroke="#f8dc86" stroke-width="1.2"/><circle cx="12" cy="12" r="6.4" fill="none" stroke="#f8dc86" stroke-width="1.5"/>',
	# quest tracker
	"quest": '<rect x="4.5" y="2.5" width="15" height="19" rx="2.6" fill="#e9c77b"/><path d="M8.3 8h7.4M8.3 12h7.4M8.3 16h4.6" stroke="#1d1a12" stroke-width="1.9" stroke-linecap="round"/>',
	"chev_up": '<path d="M5.5 15.5 12 9l6.5 6.5" fill="none" stroke="#e9c77b" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>',
	"chev_down": '<path d="M5.5 9 12 15.5 18.5 9" fill="none" stroke="#e9c77b" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>',
	"ring": '<circle cx="12" cy="12" r="8.4" fill="none" stroke="#ffffff" stroke-opacity=".82" stroke-width="2.3"/>',
	"ring_done": '<circle cx="12" cy="12" r="9.6" fill="#e0b85c"/><path d="M7.4 12.4l3.1 3.1 6.1-6.4" fill="none" stroke="#1b150a" stroke-width="2.7" stroke-linecap="round" stroke-linejoin="round"/>',
	# hotbar skills (white line glyphs)
	"stick": '<path d="M4.5 20.5 19.5 3.5" stroke="#fff" stroke-width="2.8" stroke-linecap="round"/><path d="M10.2 14.1 6.6 12.6M13.8 10 17.6 11" stroke="#fff" stroke-width="2" stroke-linecap="round"/>',
	"kame": '<circle cx="15.2" cy="12" r="5.4" fill="#fff" fill-opacity=".28" stroke="#fff" stroke-width="2"/><circle cx="15.2" cy="12" r="2.2" fill="#fff"/><path d="M2.5 7.5h5M1.5 12h6.3M2.5 16.5h5" stroke="#fff" stroke-width="2" stroke-linecap="round"/>',
	"dash": '<path d="M4.5 5.5 11 12l-6.5 6.5M12.5 5.5 19 12l-6.5 6.5" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
	"parry": '<path d="M5 5l14 14M19 5 5 19" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/><path d="M3.5 9 9 3.5M15 3.5 20.5 9" stroke="#fff" stroke-width="2" stroke-linecap="round"/>',
	"meditate": '<circle cx="12" cy="4.6" r="2.4" fill="#fff"/><path d="M12 8.4v5.2M12 10.2l-4.4 3.4M12 10.2l4.4 3.4M3.8 18.8c2.7-2.7 5.4-3.2 8.2-1.6 2.8-1.6 5.5-1.1 8.2 1.6M6 19.5h12" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>',
	"shield": '<path d="M12 2.8 19.8 6v5.6c0 4.9-3.3 8.4-7.8 9.7-4.5-1.3-7.8-4.8-7.8-9.7V6z" fill="none" stroke="#fff" stroke-width="2.1" stroke-linejoin="round"/><path d="M12 7v10" stroke="#fff" stroke-width="1.6" stroke-linecap="round" stroke-opacity=".7"/>',
	"quake": '<path d="M2.5 19.5h19" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/><path d="M12 3.5v8.5M8.5 8.8 12 12.3l3.5-3.5" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/><path d="M5 16.2c1.5-1.4 3-1.4 4.5 0M14.5 16.2c1.5-1.4 3-1.4 4.5 0" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round"/>',
	"dinh_than": '<circle cx="12" cy="4.6" r="2.4" fill="#fff"/><path d="M12 7.6v7.2M12 9.4l-3.6 2.8M12 9.4l3.6 2.8M12 14.8 9.4 20M12 14.8l2.6 5.2" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/><path d="M6.2 10.6c3.7 1.8 7.9 1.8 11.6 0M7.4 16.4c2.7 1.2 6.5 1.2 9.2 0" fill="none" stroke="#fff" stroke-width="1.7" stroke-linecap="round" stroke-opacity=".75"/>',
	"kick": '<circle cx="6.2" cy="5" r="2.3" fill="#fff"/><path d="M7.4 8.4 10.6 13l9.4-3.2M10.6 13l-2.4 4.4-3.7 2.6M7.4 8.4l-3.1 3.4" fill="none" stroke="#fff" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/><path d="M15.5 14.6l3 1.4M14 17.6l2.4 2" stroke="#fff" stroke-width="1.6" stroke-linecap="round" stroke-opacity=".7"/>',
	"lock": '<rect x="5.2" y="10.4" width="13.6" height="10.2" rx="2.2" fill="#fff"/><path d="M8.3 10.4V8a3.7 3.7 0 0 1 7.4 0v2.4" fill="none" stroke="#fff" stroke-width="2.3"/><circle cx="12" cy="15.3" r="1.5" fill="#1b1d1d"/>',
	# vfx pack skills
	"fan": '<path d="M12 21V11M12 16 3 9Q12-3 21 9Z" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"/><path d="m12 16-5-9m5 9V5m0 11 5-9" stroke="#fff" stroke-width="1.4"/>',
	"star_leap": '<path d="M12 4.5 14 9.4l5.2.4-4 3.4 1.3 5-4.5-2.8-4.5 2.8 1.3-5-4-3.4 5.2-.4z" fill="none" stroke="#fff" stroke-width="1.9" stroke-linejoin="round"/><path d="M3 12c1.2-4.6 4.2-7.4 8-8.5" fill="none" stroke="#fff" stroke-width="1.6" stroke-linecap="round" stroke-opacity=".7"/>',
	"whirlwind": '<path d="M4 6.5c4-2.2 9-2.2 13 0M6 11.5c3.4-1.8 7.6-1.8 11 0M8.5 16.5c2.6-1.3 5.6-1.3 8 0M10.5 21c1.8-.8 3.8-.8 5.5 0" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round"/>',
	"water": '<path d="M12 2.5s-6.4 7-6.4 11.7a6.4 6.4 0 0 0 12.8 0C18.4 9.5 12 2.5 12 2.5z" fill="none" stroke="#fff" stroke-width="2" stroke-linejoin="round"/><path d="M9.2 14.5a3 3 0 0 0 2.4 3" fill="none" stroke="#fff" stroke-width="1.6" stroke-linecap="round" stroke-opacity=".75"/>',
	"heal": '<circle cx="12" cy="12" r="9" fill="none" stroke="#fff" stroke-width="1.9"/><path d="M12 7.4v9.2M7.4 12h9.2" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/>',
	"fireflies": '<ellipse cx="12" cy="14" rx="3.4" ry="4.4" fill="none" stroke="#fff" stroke-width="1.9"/><path d="M9.4 10.6C7 9 6 6.8 6.8 4.6M14.6 10.6c2.4-1.6 3.4-3.8 2.6-6M12 9.6v-2" fill="none" stroke="#fff" stroke-width="1.7" stroke-linecap="round"/><circle cx="4" cy="19" r="1.1" fill="#fff"/><circle cx="20" cy="18" r="1.1" fill="#fff"/><circle cx="19" cy="6" r="1.1" fill="#fff"/>',
	# bottom-right movement cluster
	"run": '<circle cx="15.6" cy="4.2" r="2.3" fill="#fff"/><path d="M13.4 8.3 10.6 13.6l3.6 2.6-1.2 5.3M10.6 13.6l-4 1.2-2.1 3.4M13.4 8.3l3.2 3.2 3.2-.4M13.4 8.3l-4.2.6-2.2 2.8" fill="none" stroke="#fff" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"/>',
	"jump": '<path d="M12 2.2 21 11.6h-5.4v9.9H8.4v-9.9H3z" fill="#fff" stroke="#fff" stroke-width="1.2" stroke-linejoin="round"/>',
	"dodge": '<circle cx="9.3" cy="4.8" r="2.3" fill="#fff"/><path d="M10.8 8.2c2.8.6 4.4 2.7 4.3 5.4M11.2 10.6 6.8 12.6M15.1 13.6l3.4 2.4 1 4.3M15.1 13.6l-3.2 3.4 1.5 3.6M2.8 20.6h6" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>',
	# the skill-page swap button
	"swap": '<path d="M19.2 9.2A7.6 7.6 0 0 0 5.6 7.4M4.8 14.8a7.6 7.6 0 0 0 13.6 1.8" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/><path d="M19.8 3.6v5.8H14M4.2 20.4v-5.8H10" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/>',
	# map panel
	"plus": '<path d="M12 5v14M5 12h14" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/>',
	"minus": '<path d="M5 12h14" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/>',
	"close": '<path d="M6 6l12 12M18 6 6 18" stroke="#fff" stroke-width="2.6" stroke-linecap="round"/>',
	"locate": '<circle cx="12" cy="12" r="6.2" fill="none" stroke="#fff" stroke-width="2"/><circle cx="12" cy="12" r="2.4" fill="#fff"/><path d="M12 1.8v3.4M12 18.8v3.4M1.8 12h3.4M18.8 12h3.4" stroke="#fff" stroke-width="2" stroke-linecap="round"/>',
	"layers": '<path d="M12 3 2.5 8.2 12 13.4l9.5-5.2z" fill="none" stroke="#fff" stroke-width="1.9" stroke-linejoin="round"/><path d="M4.2 12.2 2.5 13.2 12 18.4l9.5-5.2-1.7-1M4.2 16.6l-1.7 1L12 22.8l9.5-5.2-1.7-1" fill="none" stroke="#fff" stroke-width="1.7" stroke-linejoin="round" stroke-opacity=".8"/>',
	"next": '<path d="M5 8l7 7 7-7" fill="none" stroke="#e9c77b" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>',
	# map places (white line glyphs on the map's badges)
	"poi_home": '<path d="M4 10.6 12 4l8 6.6V20H4z" fill="none" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/><path d="M10 20v-5.2h4V20" fill="none" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/>',
	"poi_shop": '<path d="M5.4 8.2h13.2l-1 11.8H6.4z" fill="none" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/><path d="M9 10.5V7a3 3 0 0 1 6 0v3.5" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/>',
	"poi_rail": '<rect x="6" y="3.2" width="12" height="13.4" rx="3.2" fill="none" stroke="#fff" stroke-width="2.2"/><path d="M6 10h12" stroke="#fff" stroke-width="2"/><circle cx="9.4" cy="13.3" r="1.2" fill="#fff"/><circle cx="14.6" cy="13.3" r="1.2" fill="#fff"/><path d="m8.6 20.8 1.6-4.2M15.4 20.8l-1.6-4.2" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/>',
	"poi_bus": '<rect x="5" y="3.4" width="14" height="14" rx="2.6" fill="none" stroke="#fff" stroke-width="2.2"/><path d="M5 10.8h14M8 17.4v2.8M16 17.4v2.8" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/><circle cx="8.6" cy="14.2" r="1.1" fill="#fff"/><circle cx="15.4" cy="14.2" r="1.1" fill="#fff"/>',
	"poi_giver": '<rect x="3.6" y="7.4" width="16.8" height="12.2" rx="2.2" fill="none" stroke="#fff" stroke-width="2.2"/><path d="M9 7.4V5.6A1.6 1.6 0 0 1 10.6 4h2.8A1.6 1.6 0 0 1 15 5.6v1.8M3.6 12.6h16.8" fill="none" stroke="#fff" stroke-width="2.2"/>',
	"poi_cave": '<path d="M2.8 20h18.4" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/><path d="M5 20v-6.6a7 7 0 0 1 14 0V20" fill="none" stroke="#fff" stroke-width="2.2"/><path d="M9.4 20v-3.6a2.6 2.6 0 0 1 5.2 0V20z" fill="#fff"/>',
	"poi_summit": '<path d="M2.4 20 9 8.4l3.6 5.6 2.6-3.6L21.6 20z" fill="none" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/><path d="m7.1 11.8 1.9 1.5 1.7-1.6" fill="none" stroke="#fff" stroke-width="1.7" stroke-linejoin="round"/>',
	"poi_quest": '<path d="M6.4 21V3.8" stroke="#fff" stroke-width="2.2" stroke-linecap="round"/><path d="M6.4 4.4h11.4l-2.6 4.2 2.6 4.2H6.4z" fill="#fff"/>',
	"poi_school": '<path d="M12 4.5 2.5 9.5 12 14.5l9.5-5z" fill="none" stroke="#fff" stroke-width="2.1" stroke-linejoin="round"/><path d="M6.5 11.8v4.4c3.2 2.4 7.8 2.4 11 0v-4.4M21.5 9.5v5.5" fill="none" stroke="#fff" stroke-width="2.1" stroke-linecap="round"/>',
	"poi_water": '<path d="M12 3s-6 6.6-6 11a6 6 0 0 0 12 0c0-4.4-6-11-6-11z" fill="none" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/>',
	"poi_dot": '<circle cx="12" cy="12" r="4" fill="#fff"/>',
}

static var _cache := {}


static func has(name: String) -> bool:
	return BODY.has(name)


# A texture of icon `name` rasterised for `px` logical pixels (drawn at 3×
# so it stays sharp when the canvas is scaled up).
static func tex(name: String, px: int = 24) -> Texture2D:
	var key := "%s@%d" % [name, px]
	if _cache.has(key):
		return _cache[key]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">%s</svg>' % BODY.get(name, "")
	var img := Image.new()
	var err := img.load_svg_from_string(svg, float(px * 3) / 24.0)
	if err != OK:
		return null
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_cache[key] = t
	return t
