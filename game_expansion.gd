extends Node

const WORLD_NAMES := ["Emerald Isle", "Frost Kingdom", "Lava Realm", "Starfall Galaxy"]
const WORLD_COSTS := [0, 500, 2500, 10000]
const WORLD_MULTIPLIERS := [1.0, 1.5, 2.25, 3.5]
const WORLD_FLOORS := [Color(0.25, 0.72, 0.35), Color(0.62, 0.82, 0.98), Color(0.86, 0.29, 0.13), Color(0.24, 0.17, 0.48)]
const WORLD_PATHS := [Color(0.82, 0.72, 0.48), Color(0.7, 0.82, 0.92), Color(0.3, 0.16, 0.12), Color(0.18, 0.12, 0.32)]
const PET_NAMES := ["Sprout Bunny", "Cloud Cat", "Frost Fox", "Magma Pup", "Star Dragon", "Pixel Penguin", "Clover Deer", "Comet Cub"]

var game: Node3D
var layer: CanvasLayer
var backdrop: ColorRect
var panel: Panel
var panel_title: Label
var panel_body: VBoxContainer
var panel_scroll: ScrollContainer
var toolbar: HBoxContainer
var active_panel := ""
var pets: Array = []
var eggs := 1
var equipped_pet_id := ""
var rebirths := 0
var world_index := 0
var daily_date := ""
var daily_streak := 0
var quest_progress := {"coins": 0, "eggs": 0, "upgrades": 0}
var quest_claimed := {"coins": false, "eggs": false, "upgrades": false}
var auto_level := 0
var jump_level := 0
var luck_level := 0
var respawn_clock := 0.0
var auto_clock := 0.0
var status_label: Label
var coins_quest_target := 250

func setup(game_node: Node3D) -> void:
	game = game_node
	_load_state()
	_create_interface()
	_apply_world()

func _update_status() -> void:
	if status_label:
		status_label.text = "%s  •  x%.2f COINS" % [WORLD_NAMES[world_index], get_coin_multiplier()]

func _process(delta: float) -> void:
	if game == null:
		return
	respawn_clock += delta
	if respawn_clock >= 1.8:
		respawn_clock = 0.0
		var active_coins := get_tree().get_nodes_in_group("spin_coins").size()
		if active_coins < 28:
			var spawn_x := randf_range(-22.0, 22.0)
			var spawn_z := randf_range(-22.0, 22.0)
			game.call("_spawn_coin", Vector3(spawn_x, 1.15, spawn_z), randi_range(1, 3 + world_index))
	if auto_level > 0:
		auto_clock += delta
		if auto_clock >= 1.0:
			auto_clock = 0.0
			var payout := auto_level * (1 + rebirths) * int(WORLD_MULTIPLIERS[world_index])
			_set_stat("coins", _get_stat("coins") + payout)
			_set_stat("total_coins", _get_stat("total_coins") + payout)
			_update_game_hud()

func get_coin_multiplier() -> float:
	var pet_multiplier := 1.0
	for pet in pets:
		if str(pet.get("id", "")) == equipped_pet_id:
			pet_multiplier = float(pet.get("multiplier", 1.0))
			break
	var rebirth_multiplier := 1.0 + float(rebirths) * 0.25
	return clampf(WORLD_MULTIPLIERS[world_index] * pet_multiplier * rebirth_multiplier, 1.0, 30.0)

func on_coin_collected(amount: int) -> void:
	quest_progress["coins"] = mini(coins_quest_target, int(quest_progress.get("coins", 0)) + amount)
	_update_quest_status()

func on_upgrade_bought() -> void:
	quest_progress["upgrades"] = mini(3, int(quest_progress.get("upgrades", 0)) + 1)
	_update_quest_status()
	_save_state()

func on_jump() -> void:
	# Kept as a hook for future jump and achievement quests.
	pass

func _create_interface() -> void:
	layer = CanvasLayer.new()
	layer.layer = 5
	add_child(layer)

	toolbar = HBoxContainer.new()
	toolbar.anchor_left = 0.5
	toolbar.anchor_right = 0.5
	toolbar.offset_left = -382
	toolbar.offset_right = 382
	toolbar.offset_top = 55
	toolbar.offset_bottom = 101
	toolbar.alignment = BoxContainer.ALIGNMENT_CENTER
	toolbar.add_theme_constant_override("separation", 4)
	layer.add_child(toolbar)

	var tabs := [
		["SHOP", "shop"], ["PETS", "pets"], ["WORLDS", "worlds"], ["QUESTS", "quests"], ["BAG", "inventory"],
		["REBIRTH", "rebirth"], ["SOCIAL", "social"], ["ADMIN", "admin"], ["SETTINGS", "settings"]
	]
	for tab in tabs:
		var button := _make_button(tab[0], 13)
		button.custom_minimum_size = Vector2(80, 42)
		button.pressed.connect(_open_panel.bind(tab[1]))
		toolbar.add_child(button)

	backdrop = ColorRect.new()
	backdrop.color = Color(0.0, 0.015, 0.04, 0.78)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.visible = false
	layer.add_child(backdrop)

	panel = Panel.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -245
	panel.offset_right = 245
	panel.offset_top = -255
	panel.offset_bottom = 255
	panel.visible = false
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.025, 0.055, 0.13, 0.99)
	panel_style.border_color = Color(0.26, 0.76, 1.0)
	panel_style.set_border_width_all(3)
	panel_style.set_corner_radius_all(22)
	panel.add_theme_stylebox_override("panel", panel_style)
	layer.add_child(panel)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	margin.add_child(outer)

	var header := HBoxContainer.new()
	outer.add_child(header)
	panel_title = _make_label("LEGEND MENU", 26)
	panel_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(panel_title)
	var close := _make_button("CLOSE  X", 14)
	close.custom_minimum_size = Vector2(92, 40)
	close.pressed.connect(_close_panel)
	header.add_child(close)

	panel_scroll = ScrollContainer.new()
	panel_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(panel_scroll)
	panel_body = VBoxContainer.new()
	panel_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel_body.add_theme_constant_override("separation", 10)
	panel_scroll.add_child(panel_body)

func _make_label(value: String, size: int = 17) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.65))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 2)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func _make_button(value: String, size: int = 17) -> Button:
	var button := Button.new()
	button.text = value
	button.add_theme_font_size_override("font_size", size)
	button.custom_minimum_size = Vector2(170, 48)
	button.focus_mode = Control.FOCUS_NONE
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.075, 0.20, 0.39, 0.98)
	normal.border_color = Color(0.25, 0.68, 0.96)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(12)
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate()
	hover.bg_color = Color(0.12, 0.34, 0.58, 1.0)
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.035, 0.11, 0.24, 1.0)
	pressed.border_color = Color(1.0, 0.82, 0.34)
	button.add_theme_stylebox_override("pressed", pressed)
	return button

func _add_text(value: String, size: int = 17) -> void:
	panel_body.add_child(_make_label(value, size))

func _add_action(value: String, action: Callable, disabled: bool = false) -> Button:
	var button := _make_button(value, 16)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.disabled = disabled
	button.pressed.connect(action)
	panel_body.add_child(button)
	return button

func _add_separator() -> void:
	var line := HSeparator.new()
	line.add_theme_color_override("separator_color", Color(0.22, 0.48, 0.68, 0.8))
	panel_body.add_child(line)

func _clear_body() -> void:
	for child in panel_body.get_children():
		child.queue_free()

func _open_panel(name: String) -> void:
	active_panel = name
	panel.visible = true
	backdrop.visible = true
	panel_title.text = _panel_heading(name)
	_clear_body()
	match name:
		"shop":
			_build_shop_extra()
		"pets":
			_build_pets()
		"worlds":
			_build_worlds()
		"quests":
			_build_quests()
		"inventory":
			_build_inventory()
		"rebirth":
			_build_rebirth()
		"social":
			_build_social()
		"admin":
			_build_admin()
		"settings":
			_build_settings()
		_:
			_build_overview()

func _panel_heading(name: String) -> String:
	match name:
		"shop": return "UPGRADE SHOP"
		"pets": return "PET LAB"
		"worlds": return "WORLD SELECT"
		"quests": return "QUEST BOARD"
		"inventory": return "LEGEND INVENTORY"
		"rebirth": return "REBIRTH ALTAR"
		"social": return "SOCIAL HUB"
		"admin": return "PUPPE ADMIN"
		"settings": return "GAME SETTINGS"
	return "LEGEND MENU"

func _close_panel() -> void:
	panel.visible = false
	backdrop.visible = false
	active_panel = ""

func _build_overview() -> void:
	_add_text("WELCOME, LEGEND!", 23)
	_add_text("Collect coins, hatch pets, unlock worlds and build your legacy.")
	_add_text("Your progress is saved on this device. Online features are shown separately until a secure server is connected.")

func _build_pets() -> void:
	_add_text("EGGS: %d    •    PETS: %d / 100" % [eggs, pets.size()], 20)
	_add_text("Pets boost every coin you collect. Better rarities give bigger boosts.")
	_add_action("BUY MYSTERY EGG  •  250 COINS", _buy_egg)
	_add_action("HATCH ONE EGG  •  %d READY" % eggs, _hatch_egg, eggs <= 0)
	_add_separator()
	if pets.is_empty():
		_add_text("Your pet collection is empty. Hatch your first egg!")
	else:
		for pet in pets:
			var equipped := str(pet.get("id", "")) == equipped_pet_id
			var info := "%s  •  %s  •  x%.2f coins" % [str(pet.get("name", "Unknown Pet")), str(pet.get("rarity", "Common")), float(pet.get("multiplier", 1.0))]
			_add_text(("★ " if equipped else "• ") + info, 15)
			if not equipped:
				_add_action("EQUIP " + str(pet.get("name", "PET")).to_upper(), _equip_pet.bind(str(pet.get("id", ""))))
		if equipped_pet_id != "":
			_add_action("UNEQUIP ACTIVE PET", _equip_pet.bind(""))

func _buy_egg() -> void:
	if _get_stat("coins") < 250:
		_show_message("YOU NEED 250 COINS FOR AN EGG")
		return
	_set_stat("coins", _get_stat("coins") - 250)
	eggs += 1
	_update_game_hud()
	_save_state()
	_show_message("MYSTERY EGG ADDED TO YOUR BAG!")
	_open_panel("pets")

func _hatch_egg() -> void:
	if eggs <= 0:
		_show_message("BUY AN EGG FIRST!")
		return
	eggs -= 1
	var roll := randf()
	var rarity := "Common"
	var multiplier := 1.12
	if roll > 0.997 - minf(0.015, float(luck_level) * 0.002):
		rarity = "MYTHIC"
		multiplier = 3.2
	elif roll > 0.975 - minf(0.08, float(luck_level) * 0.006):
		rarity = "LEGENDARY"
		multiplier = 2.25
	elif roll > 0.88:
		rarity = "EPIC"
		multiplier = 1.7
	elif roll > 0.58:
		rarity = "RARE"
		multiplier = 1.32
	var pet_name: String = PET_NAMES[randi_range(0, PET_NAMES.size() - 1)]
	var pet_id := "%s_%d" % [pet_name.to_lower().replace(" ", "_"), Time.get_ticks_usec()]
	var pet := {"id": pet_id, "name": pet_name, "rarity": rarity, "multiplier": multiplier}
	pets.append(pet)
	if equipped_pet_id == "":
		equipped_pet_id = pet_id
	quest_progress["eggs"] = mini(1, int(quest_progress.get("eggs", 0)) + 1)
	_update_game_hud()
	_save_state()
	_show_message("%s PET HATCHED!  %s  x%.2f" % [rarity, pet_name, multiplier])
	_open_panel("pets")

func _equip_pet(pet_id: String) -> void:
	equipped_pet_id = pet_id
	_save_state()
	_show_message("PET EQUIPPED!" if pet_id != "" else "PET UNEQUIPPED")
	_open_panel("pets")

func _build_worlds() -> void:
	_add_text("Choose a world. Each world increases the coins you earn.", 17)
	for i in range(WORLD_NAMES.size()):
		var unlocked := _get_stat("total_coins") >= WORLD_COSTS[i]
		var status := "CURRENT" if world_index == i else ("UNLOCKED" if unlocked else "NEED %s LIFETIME COINS" % _format_number(WORLD_COSTS[i]))
		_add_action("%s  •  x%.2f  •  %s" % [WORLD_NAMES[i].to_upper(), WORLD_MULTIPLIERS[i], status], _switch_world.bind(i), not unlocked or world_index == i)

func _switch_world(index: int) -> void:
	if index < 0 or index >= WORLD_NAMES.size():
		return
	if _get_stat("total_coins") < WORLD_COSTS[index]:
		_show_message("KEEP COLLECTING TO UNLOCK THIS WORLD")
		return
	world_index = index
	_apply_world()
	_save_state()
	_show_message("WELCOME TO %s!" % WORLD_NAMES[index].to_upper())
	_open_panel("worlds")

func _apply_world() -> void:
	if game == null:
		return
	var island := game.get_node_or_null("Island") as MeshInstance3D
	if island:
		island.material_override = _make_world_material(WORLD_FLOORS[world_index])
	var path := game.get_node_or_null("Path") as MeshInstance3D
	if path:
		path.material_override = _make_world_material(WORLD_PATHS[world_index])
	var world_env := game.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if world_env and world_env.environment and world_env.environment.sky:
		var sky_mat := world_env.environment.sky.sky_material as ProceduralSkyMaterial
		if sky_mat:
			var tops := [Color(0.12, 0.38, 0.78), Color(0.18, 0.38, 0.72), Color(0.35, 0.08, 0.04), Color(0.06, 0.035, 0.2)]
			var horizons := [Color(0.65, 0.84, 1.0), Color(0.72, 0.86, 0.98), Color(1.0, 0.4, 0.12), Color(0.42, 0.28, 0.72)]
			sky_mat.sky_top_color = tops[world_index]
			sky_mat.sky_horizon_color = horizons[world_index]
	var world_label := game.get_node_or_null("HUD/WorldName")
	if world_label is Label:
		world_label.text = WORLD_NAMES[world_index].to_upper()

func _make_world_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.82
	return material

func _build_quests() -> void:
	_add_text("Complete missions and claim rewards. Progress is saved locally.", 16)
	var coin_progress := int(quest_progress.get("coins", 0))
	_add_text("COIN RUSH  •  %s / %s coins" % [_format_number(coin_progress), _format_number(coins_quest_target)], 18)
	_add_action("CLAIM 250 COINS + 5 GEMS", _claim_quest.bind("coins"), coin_progress < coins_quest_target or bool(quest_claimed.get("coins", false)))
	_add_separator()
	var egg_progress := int(quest_progress.get("eggs", 0))
	_add_text("PET TAMER  •  %d / 1 egg hatched" % egg_progress, 18)
	_add_action("CLAIM 100 COINS + 20 GEMS", _claim_quest.bind("eggs"), egg_progress < 1 or bool(quest_claimed.get("eggs", false)))
	_add_separator()
	var upgrade_progress := int(quest_progress.get("upgrades", 0))
	_add_text("UPGRADE FAN  •  %d / 3 upgrades bought" % upgrade_progress, 18)
	_add_action("CLAIM 300 COINS + 10 GEMS", _claim_quest.bind("upgrades"), upgrade_progress < 3 or bool(quest_claimed.get("upgrades", false)))
	_add_separator()
	_add_text("DAILY STREAK: %d" % daily_streak, 20)
	_add_action("CLAIM DAILY BONUS  •  +%d COINS + 5 GEMS" % (100 + daily_streak * 25), _claim_daily)

func _claim_quest(key: String) -> void:
	if bool(quest_claimed.get(key, false)):
		return
	var progress := int(quest_progress.get(key, 0))
	var target := 1 if key == "eggs" else (3 if key == "upgrades" else coins_quest_target)
	if progress < target:
		return
	var coin_reward := 250
	var gem_reward := 5
	if key == "eggs":
		coin_reward = 100
		gem_reward = 20
	elif key == "upgrades":
		coin_reward = 300
		gem_reward = 10
	quest_claimed[key] = true
	_set_stat("coins", _get_stat("coins") + coin_reward)
	_set_stat("gems", _get_stat("gems") + gem_reward)
	_update_game_hud()
	_save_state()
	_show_message("QUEST REWARD CLAIMED!")
	_open_panel("quests")

func _claim_daily() -> void:
	var today := Time.get_date_string_from_system()
	if daily_date == today:
		_show_message("DAILY BONUS ALREADY CLAIMED!")
		return
	daily_date = today
	daily_streak += 1
	var reward := 100 + (daily_streak - 1) * 25
	_set_stat("coins", _get_stat("coins") + reward)
	_set_stat("gems", _get_stat("gems") + 5)
	_update_game_hud()
	_save_state()
	_show_message("DAILY BONUS! +%d COINS +5 GEMS" % reward)
	_open_panel("quests")

func _update_quest_status() -> void:
	if active_panel == "quests":
		_open_panel("quests")
	_save_state()

func _build_inventory() -> void:
	_add_text("YOUR EQUIPPED LOADOUT", 20)
	var selected := int(game.get("selected_skin")) if game else 0
	var skins: Array = game.get("owned_skins") if game else []
	var skin_names := ["Blue Starter", "Flame", "Galaxy", "Neon", "Golden", "Bubblegum"]
	selected = clampi(selected, 0, skin_names.size() - 1)
	_add_text("SKIN: %s" % str(skin_names[selected]), 17)
	var owned_count := 0
	for skin in skins:
		if bool(skin):
			owned_count += 1
	_add_text("OWNED SKINS: %d / %d" % [owned_count, skins.size()], 15)
	_add_text("ACTIVE PET: %s" % _equipped_pet_name(), 17)
	_add_text("PET COLLECTION: %d" % pets.size(), 17)
	_add_text("EGGS IN BAG: %d" % eggs, 17)
	_add_text("UPGRADES  •  Auto: %d  Jump: %d  Luck: %d" % [auto_level, jump_level, luck_level], 15)
	_add_action("OPEN PET COLLECTION", _open_panel.bind("pets"))

func _equipped_pet_name() -> String:
	for pet in pets:
		if str(pet.get("id", "")) == equipped_pet_id:
			return str(pet.get("name", "Pet"))
	return "None"

func _build_rebirth() -> void:
	var needed := 5000 + rebirths * 5000
	_add_text("REBIRTHS: %d" % rebirths, 22)
	_add_text("Rebirth resets your current coins and normal upgrades, but keeps pets, skins, gems and worlds. You gain a permanent +25%% coin multiplier.", 16)
	_add_text("REQUIREMENT: %s / %s COINS" % [_format_number(_get_stat("coins")), _format_number(needed)], 18)
	_add_action("REBIRTH NOW  •  PERMANENT BONUS", _do_rebirth, _get_stat("coins") < needed)

func _do_rebirth() -> void:
	var needed := 5000 + rebirths * 5000
	if _get_stat("coins") < needed:
		return
	rebirths += 1
	_set_stat("coins", 0)
	_set_stat("power", 1)
	_set_stat("speed", 8.0)
	auto_level = 0
	jump_level = 0
	luck_level = 0
	_update_game_hud()
	_save_state()
	_show_message("REBIRTH %d COMPLETE! MULTIPLIER UP!" % rebirths)
	_open_panel("rebirth")

func _build_social() -> void:
	_add_text("MULTIPLAYER & TRADING", 21)
	_add_text("ONLINE STATUS: NOT CONNECTED", 19)
	_add_text("This APK currently plays offline. Real player rooms, live chat, friend lists and item trading need a trusted multiplayer server and account sign-in.", 16)
	_add_action("FIND PLAYERS  •  SERVER NOT CONFIGURED", func(): _show_message("ONLINE SERVER IS NOT CONNECTED"), true)
	_add_action("CREATE TRADE  •  SERVER NOT CONFIGURED", func(): _show_message("SECURE TRADING IS NOT ENABLED"), true)
	_add_text("Your offline progress continues to work without an internet connection.", 15)

func _build_admin() -> void:
	_add_text("PUPPE ADMIN  •  CONTROL CENTER", 21)
	_add_text("LOCAL DIAGNOSTICS  •  READ ONLY", 16)
	_add_text("Game build: Godot 4.3 Android")
	_add_text("Session: Offline single-player")
	_add_text("World: %s" % WORLD_NAMES[world_index])
	_add_text("FPS: %d" % Engine.get_frames_per_second())
	_add_text("Coins: %s    Gems: %s" % [_format_number(_get_stat("coins")), _format_number(_get_stat("gems"))])
	_add_text("Pets: %d    Rebirths: %d" % [pets.size(), rebirths])
	_add_separator()
	_add_text("SERVER ADMINISTRATION IS LOCKED", 18)
	_add_text("Player search, kick/ban, reports, announcements, role management and server controls require authenticated server-side admin permissions. This offline client cannot grant itself admin rights or moderate real accounts.", 15)
	_add_action("REFRESH LOCAL DIAGNOSTICS", _refresh_admin)
	_add_action("PLAYER MODERATION  •  SERVER REQUIRED", func(): _show_message("CONNECT SECURE ADMIN SERVER FIRST"), true)
	_add_action("SERVER SETTINGS  •  SERVER REQUIRED", func(): _show_message("CONNECT SECURE ADMIN SERVER FIRST"), true)

func _refresh_admin() -> void:
	_open_panel("admin")

func _build_settings() -> void:
	_add_text("AUDIO", 19)
	var music_state := bool(game.get("music_enabled")) if game else true
	var sfx_state := bool(game.get("sfx_enabled")) if game else true
	_add_action("MUSIC: " + ("ON" if music_state else "OFF"), _toggle_music)
	_add_action("SOUND EFFECTS: " + ("ON" if sfx_state else "OFF"), _toggle_sfx)
	_add_separator()
	_add_text("FRAME RATE LIMIT", 19)
	for fps in [30, 60, 90, 120]:
		_add_action("%d FPS" % fps, _set_fps.bind(fps), Engine.max_fps == fps)
	_add_separator()
	_add_text("SAVE STATUS: LOCAL DEVICE SAVE ENABLED", 15)
	_add_text("Cloud saves are not connected in this build. Do not uninstall the game before backing up your save.", 14)

func _toggle_music() -> void:
	if game:
		game.call("_toggle_music")
	_open_panel("settings")

func _toggle_sfx() -> void:
	if game:
		game.set("sfx_enabled", not bool(game.get("sfx_enabled")))
	_save_state()
	_open_panel("settings")

func _set_fps(value: int) -> void:
	Engine.max_fps = value
	_show_message("FPS LIMIT SET TO %d" % value)
	_open_panel("settings")

func _buy_upgrade(kind: String) -> void:
	var level := auto_level if kind == "auto" else (jump_level if kind == "jump" else luck_level)
	var base_cost := 300 if kind == "auto" else (450 if kind == "jump" else 600)
	var cost := base_cost * (level + 1) * (level + 1)
	if _get_stat("coins") < cost:
		_show_message("NEED %s COINS!" % _format_number(cost))
		return
	_set_stat("coins", _get_stat("coins") - cost)
	if kind == "auto":
		auto_level += 1
	elif kind == "jump":
		jump_level += 1
		if game:
			game.set("jump_power", 8.5 + float(jump_level) * 0.8)
	else:
		luck_level += 1
	on_upgrade_bought()
	_update_game_hud()
	_save_state()
	_show_message("UPGRADE PURCHASED!")
	_open_panel("shop")

func _build_shop_extra() -> void:
	_add_text("EXTRA UPGRADES", 20)
	_add_text("Auto coins: %d  •  Jump: %d  •  Egg luck: %d" % [auto_level, jump_level, luck_level])
	_add_action("AUTO COINS  •  %s" % _format_number(300 * (auto_level + 1) * (auto_level + 1)), _buy_upgrade.bind("auto"))
	_add_action("JUMP POWER  •  %s" % _format_number(450 * (jump_level + 1) * (jump_level + 1)), _buy_upgrade.bind("jump"))
	_add_action("EGG LUCK  •  %s" % _format_number(600 * (luck_level + 1) * (luck_level + 1)), _buy_upgrade.bind("luck"))

func _update_game_hud() -> void:
	if game:
		game.call("_update_hud")
		game.call("_save_game")

func _get_stat(key: String) -> int:
	if game == null:
		return 0
	return int(game.get(key))

func _set_stat(key: String, value: Variant) -> void:
	if game:
		game.set(key, value)

func _format_number(value: int) -> String:
	if value >= 1000000:
		return "%.1fM" % (float(value) / 1000000.0)
	if value >= 1000:
		return "%.1fK" % (float(value) / 1000.0)
	return str(value)

func _show_message(value: String) -> void:
	if game:
		game.call("_show_message", value)

func _save_state() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("expansion", "pets", pets)
	cfg.set_value("expansion", "eggs", eggs)
	cfg.set_value("expansion", "equipped_pet_id", equipped_pet_id)
	cfg.set_value("expansion", "rebirths", rebirths)
	cfg.set_value("expansion", "world_index", world_index)
	cfg.set_value("expansion", "daily_date", daily_date)
	cfg.set_value("expansion", "daily_streak", daily_streak)
	cfg.set_value("expansion", "quest_progress", quest_progress)
	cfg.set_value("expansion", "quest_claimed", quest_claimed)
	cfg.set_value("expansion", "auto_level", auto_level)
	cfg.set_value("expansion", "jump_level", jump_level)
	cfg.set_value("expansion", "luck_level", luck_level)
	cfg.save("user://clicker_legends_expansion.cfg")

func _load_state() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://clicker_legends_expansion.cfg") != OK:
		return
	var loaded_pets: Variant = cfg.get_value("expansion", "pets", [])
	pets = loaded_pets if loaded_pets is Array else []
	eggs = clampi(int(cfg.get_value("expansion", "eggs", 1)), 0, 100)
	equipped_pet_id = str(cfg.get_value("expansion", "equipped_pet_id", ""))
	rebirths = clampi(int(cfg.get_value("expansion", "rebirths", 0)), 0, 10000)
	world_index = clampi(int(cfg.get_value("expansion", "world_index", 0)), 0, WORLD_NAMES.size() - 1)
	daily_date = str(cfg.get_value("expansion", "daily_date", ""))
	daily_streak = clampi(int(cfg.get_value("expansion", "daily_streak", 0)), 0, 100000)
	var saved_progress: Variant = cfg.get_value("expansion", "quest_progress", quest_progress)
	if saved_progress is Dictionary:
		quest_progress = saved_progress
	var saved_claimed: Variant = cfg.get_value("expansion", "quest_claimed", quest_claimed)
	if saved_claimed is Dictionary:
		quest_claimed = saved_claimed
	auto_level = clampi(int(cfg.get_value("expansion", "auto_level", 0)), 0, 100)
	jump_level = clampi(int(cfg.get_value("expansion", "jump_level", 0)), 0, 100)
	luck_level = clampi(int(cfg.get_value("expansion", "luck_level", 0)), 0, 100)
