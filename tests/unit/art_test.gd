extends TestCase
## Phase 6 art: every sprite frame the view code asks for exists in the
## generated atlas map, the frames lie inside their textures, the textures
## and fonts load, and the palette keeps the names the code uses.


func _frames_used() -> Array[String]:
	var names: Array[String] = ["player_detail_idle", "player_detail_idle_up", "eye_white", "eye_pupil", "fx_glow", "fx_spark",
			"fx_ring", "fx_shard", "fx_confetti", "icon_crown", "icon_broken", "icon_life"]
	for i in 6:
		names.append("player_body_%d" % i)
		names.append("player_detail_%d" % i)
		names.append("player_body_%d_up" % i)
		names.append("player_detail_%d_up" % i)
		names.append("power_orb_%d" % i)
	for i in 8:
		names.append("player_death_%d" % i)
		names.append("bonus_%d" % i)
	for i in 4:
		names.append("power_aura_%d" % i)
		names.append("enemy_%d_fright" % i)
		names.append("enemy_%d_flash" % i)
		for f in 6:
			names.append("enemy_%d_%d" % [i, f])
	return names


func test_every_used_frame_exists_inside_the_atlas() -> void:
	var tex := Art.actors()
	check(tex != null, "actors atlas loads")
	var bounds := Rect2(Vector2.ZERO, tex.get_size())
	for n in _frames_used():
		check(AtlasFrames.ACTORS.has(n), "frame %s" % n)
		if AtlasFrames.ACTORS.has(n):
			check(bounds.encloses(AtlasFrames.ACTORS[n]), "frame %s inside the atlas" % n)


func test_environment_tiles_and_textures() -> void:
	var env := Art.env()
	check(env != null, "env tileset loads")
	for n in ["floor_0", "floor_1", "floor_2", "floor_3", "wall_fill", "gate", "house"]:
		check(AtlasFrames.ENV.has(n) and Rect2(Vector2.ZERO, env.get_size()).encloses(AtlasFrames.ENV[n]), "tile %s" % n)
	for p in [Art.PELLET_PATH, Art.BG_MENU_PATH, Art.BG_GAME_PATH, "res://assets/ui/dpad.png"]:
		check(load(p) is Texture2D, "loads %s" % p)


func test_fonts_have_a_fallback_for_other_scripts() -> void:
	for kind in ["ui", "ui_bold", "title"]:
		var f := Art.font(kind)
		check(f != null and f != ThemeDB.fallback_font, "font %s loads" % kind)
		check(f.fallbacks.size() > 0, "font %s falls back for Persian names" % kind)


func test_palette_cycles_and_sizes() -> void:
	check_eq(Palette.wall(0), Palette.wall(Palette.WALLS.size()), "wall colours cycle")
	check_eq(Palette.PACS.size(), 8, "eight player colours")
	check_eq(Palette.ENEMIES.size(), 4, "four enemy designs")
	check_eq(Palette.BONUS.size(), 8, "eight bonus tiers")
