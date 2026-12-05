class_name Art
## Shared Phase 6 assets: the sprite atlases and the fonts, loaded once.
## Frame rectangles come from AtlasFrames (generated with the PNGs by
## tools/art/gen_art.py).

const ACTORS_PATH := "res://assets/sprites/actors.png"
const PELLET_PATH := "res://assets/sprites/pellet.png"
const ENV_PATH := "res://assets/env/env.png"
const BG_MENU_PATH := "res://assets/ui/bg_menu.png"
const BG_GAME_PATH := "res://assets/ui/bg_game.png"

static var _actors: Texture2D
static var _env: Texture2D
static var _fonts := {}


static func actors() -> Texture2D:
	if _actors == null:
		_actors = load(ACTORS_PATH)
	return _actors


static func env() -> Texture2D:
	if _env == null:
		_env = load(ENV_PATH)
	return _env


static func rect(frame: String) -> Rect2:
	return AtlasFrames.ACTORS[frame]


static func env_rect(tile: String) -> Rect2:
	return AtlasFrames.ENV[tile]


## Draws an actor-atlas frame centred on `c`, `size` px square.
static func draw(ci: CanvasItem, frame: String, c: Vector2, size: float, modulate: Color = Color.WHITE) -> void:
	ci.draw_texture_rect_region(actors(), Rect2(c - Vector2(size, size) * 0.5, Vector2(size, size)), AtlasFrames.ACTORS[frame], modulate)


## Draws a frame that faces +x in the atlas so that it faces `dir`, without
## a canvas transform (transforms break 2D batching): left mirrors the
## source rect, down transposes it, up uses the frame's "_up" copy. `along` and
## `across` are the drawn sizes along and across the facing (squash).
## Sprites drawn this way must be symmetric about their horizontal axis and
## have an "_up" frame in the atlas.
static func draw_facing(ci: CanvasItem, frame: String, c: Vector2, along: float, across: float, dir: int, modulate: Color = Color.WHITE) -> void:
	var src: Rect2 = AtlasFrames.ACTORS[frame]
	var tex := actors()
	# a source rect with a negative width mirrors the frame along its x (the facing)
	var mirrored := Rect2(src.position.x + src.size.x, src.position.y, -src.size.x, src.size.y)
	match dir:
		Dir.LEFT:
			ci.draw_texture_rect_region(tex, Rect2(c - Vector2(along, across) * 0.5, Vector2(along, across)), mirrored, modulate)
		Dir.DOWN:
			ci.draw_texture_rect_region(tex, Rect2(c - Vector2(across, along) * 0.5, Vector2(across, along)), src, modulate, true)
		Dir.UP:
			# its own pre-rotated frame: flips do not combine with transpose
			ci.draw_texture_rect_region(tex, Rect2(c - Vector2(across, along) * 0.5, Vector2(across, along)), AtlasFrames.ACTORS[frame + "_up"], modulate)
		_:
			ci.draw_texture_rect_region(tex, Rect2(c - Vector2(along, across) * 0.5, Vector2(along, across)), src, modulate)


## A standalone texture of one frame (for TextureRect icons).
static func frame_texture(frame: String) -> AtlasTexture:
	var t := AtlasTexture.new()
	t.atlas = actors()
	t.region = AtlasFrames.ACTORS[frame]
	return t


## "ui": Play Regular, "ui_bold": Play Bold, "title": League Spartan Black.
## The engine's default font is the fallback (Persian and other scripts).
static func font(kind: String) -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var path: String = {"ui": "res://assets/fonts/Play-Regular.ttf",
			"ui_bold": "res://assets/fonts/Play-Bold.ttf",
			"title": "res://assets/fonts/LeagueSpartan-Black.otf"}[kind]
	var f: FontFile = load(path)
	if f == null:
		return ThemeDB.fallback_font
	f = f.duplicate()
	f.fallbacks = [ThemeDB.fallback_font]
	_fonts[kind] = f
	return f
