extends Node3D

const JOYSTICK_SCRIPT = preload("res://joystick.gd")
const SKIN_COLORS := [Color(0.18, 0.62, 1.0), Color(1.0, 0.35, 0.28), Color(0.65, 0.35, 1.0), Color(0.2, 0.85, 0.55), Color(1.0, 0.72, 0.16), Color(0.96, 0.45, 0.78)]
const SKIN_NAMES := ["Blue Starter", "Flame", "Galaxy", "Neon", "Golden", "Bubblegum"]

var player: CharacterBody3D
var camera: Camera3D
var joystick: MobileJoystick
var hud: CanvasLayer
var coins := 0
var gems := 0
var power := 1
var selected_skin := 0
var owned_skins := [true, false, false, false, false, false]
var speed := 8.0
var jump_power := 8.5
var shop_panel: Panel
var skins_panel: Panel
var coins_label: Label
var gems_label: Label
var message_label: Label
var jump_button: Button
var camera_yaw := 0.0
var camera_pitch := -0.22
var touch_look_id := -1
var last_touch := Vector2.ZERO
var world_time := 0.0
var music_player: AudioStreamPlayer
var sfx_player: AudioStreamPlayer
var music_enabled := true
var sfx_enabled := true
var total_coins := 0
var quest_progress := 0
var quest_target := 20
var quest_reward := 40
var combo_count := 0
var combo_timer := 0.0
var bonus_day := ""
var bonus_claimed := false
var level_label: Label
var quest_label: Label
var sound_button: Button
var save_timer := 0.0
var expansion: Node

func _ready() -> void:
	randomize()
	_load_game()
	_setup_audio()
	_build_world()
	_build_player()
	_build_hud()
	expansion = Node.new()
	expansion.name = "GameExpansion"
	expansion.set_script(preload("res://game_expansion.gd"))
	add_child(expansion)
	expansion.call("setup", self)
	_spawn_coin_field()
	_update_hud()
	_show_message("WELCOME BACK, LEGEND!")

func _process(delta: float) -> void:
	world_time += delta
	save_timer += delta
	combo_timer = maxf(0.0, combo_timer - delta)
	if combo_timer <= 0.0:
		combo_count = 0
	if save_timer >= 12.0:
		save_timer = 0.0
		_save_game()
	if player and camera:
		var target := player.global_position + Vector3(0, 2.0, 0)
		var offset := Vector3(sin(camera_yaw) * 7.0, 3.4 + camera_pitch * 3.0, cos(camera_yaw) * 7.0)
		camera.global_position = camera.global_position.lerp(target + offset, min(1.0, delta * 7.0))
		camera.look_at(target, Vector3.UP)
	for coin in get_tree().get_nodes_in_group("spin_coins"):
		coin.rotate_y(delta * 1.6)
		coin.position.y = coin.get_meta("base_y", 1.2) + sin(world_time * 2.5 + coin.get_instance_id() % 10) * 0.12

func _physics_process(delta: float) -> void:
	if not player:
		return
	var input_vec := joystick.vector if joystick else Vector2.ZERO
	var forward := -camera.global_basis.z
	forward.y = 0
	forward = forward.normalized()
	var right := camera.global_basis.x
	right.y = 0
	right = right.normalized()
	var direction := (right * input_vec.x + forward * input_vec.y).normalized()
	player.velocity.x = direction.x * speed
	player.velocity.z = direction.z * speed
	if direction.length() > 0.1:
		var target_angle := atan2(direction.x, direction.z)
		player.rotation.y = lerp_angle(player.rotation.y, target_angle, delta * 12.0)
	if not player.is_on_floor():
		player.velocity.y -= 22.0 * delta
	player.move_and_slide()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and event.position.x > get_viewport().size.x * 0.48:
			touch_look_id = event.index
			last_touch = event.position
		elif not event.pressed and event.index == touch_look_id:
			touch_look_id = -1
	elif event is InputEventScreenDrag and event.index == touch_look_id:
		var delta: Vector2 = event.position - last_touch
		last_touch = event.position
		camera_yaw -= delta.x * 0.006
		camera_pitch = clamp(camera_pitch - delta.y * 0.003, -0.75, 0.25)
	elif event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		camera_yaw -= event.relative.x * 0.006
		camera_pitch = clamp(camera_pitch - event.relative.y * 0.003, -0.75, 0.25)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			_jump()

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.12, 0.38, 0.78)
	sky_mat.sky_horizon_color = Color(0.65, 0.84, 1.0)
	sky.sky_material = sky_mat
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.83, 1.0)
	environment.ambient_light_energy = 0.8
	env.environment = environment
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -32, 0)
	sun.light_energy = 1.25
	add_child(sun)
	_make_box("Island", Vector3(0, -0.65, 0), Vector3(64, 1.2, 64), Color(0.25, 0.72, 0.35))
	_make_box("Path", Vector3(0, -0.02, -3), Vector3(8, 0.12, 38), Color(0.82, 0.72, 0.48))
	for i in range(24):
		var x := randf_range(-27, 27)
		var z := randf_range(-27, 27)
		if abs(x) < 6 and abs(z) < 17:
			continue
		_make_tree(Vector3(x, 0, z))
	_make_portal(Vector3(-18, 0, -17), Color(0.2, 0.75, 1), "ICE WORLD")
	_make_portal(Vector3(18, 0, -17), Color(1, 0.35, 0.16), "LAVA WORLD")
	_make_box("Spawn platform", Vector3(0, 0.04, 8), Vector3(12, 0.3, 8), Color(0.35, 0.55, 0.95))

func _make_box(label: String, pos: Vector3, dimensions: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = dimensions
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = mesh
	instance.position = pos
	instance.material_override = _material(color)
	add_child(instance)
	return instance

func _make_tree(pos: Vector3) -> void:
	var trunk := _make_box("Tree trunk", pos + Vector3(0, 1.0, 0), Vector3(0.55, 2.0, 0.55), Color(0.38, 0.2, 0.1))
	var crown := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 1.35
	mesh.height = 2.5
	crown.mesh = mesh
	crown.position = pos + Vector3(0, 2.6, 0)
	crown.material_override = _material([Color(0.1,0.55,0.2),Color(0.16,0.68,0.3),Color(0.25,0.62,0.18)][randi_range(0,2)])
	add_child(crown)

func _make_portal(pos: Vector3, color: Color, label: String) -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.1
	torus.outer_radius = 1.4
	ring.mesh = torus
	ring.position = pos + Vector3(0, 2.1, 0)
	ring.rotation.x = PI * 0.5
	ring.material_override = _material(color, 0.25)
	add_child(ring)
	var pillar := _make_box(label, pos + Vector3(0, 1, 0), Vector3(3.2, 2.0, 0.5), color.darkened(0.35))
	var tag := Label3D.new()
	tag.text = label
	tag.position = pos + Vector3(0, 3.2, 0)
	tag.font_size = 48
	add_child(tag)

func _material(color: Color, metallic: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = 0.38
	return mat

func _build_player() -> void:
	player = CharacterBody3D.new()
	player.name = "Player"
	player.position = Vector3(0, 1.0, 8)
	var collider := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.48
	capsule.height = 1.9
	collider.shape = capsule
	collider.position.y = 0.95
	player.add_child(collider)
	var body := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.48
	body_mesh.height = 1.9
	body.mesh = body_mesh
	body.position.y = 0.95
	body.name = "Body"
	player.add_child(body)
	var head := MeshInstance3D.new()
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.42
	head_mesh.height = 0.84
	head.mesh = head_mesh
	head.position = Vector3(0, 2.12, 0)
	head.material_override = _material(Color(1.0, 0.78, 0.58))
	player.add_child(head)
	var face := Label3D.new()
	face.text = "•  •\n  ▱"
	face.position = Vector3(0, 2.12, -0.39)
	face.font_size = 36
	face.modulate = Color(0.12, 0.08, 0.1)
	player.add_child(face)
	add_child(player)
	_apply_skin()
	camera = Camera3D.new()
	camera.current = true
	camera.fov = 72
	add_child(camera)
	camera.global_position = Vector3(0, 4, 16)

func _apply_skin() -> void:
	if player:
		var body := player.get_node_or_null("Body") as MeshInstance3D
		if body:
			body.material_override = _material(SKIN_COLORS[selected_skin])

func _spawn_coin_field() -> void:
	for i in range(36):
		var x := randf_range(-22, 22)
		var z := randf_range(-22, 22)
		if abs(x) < 4 and z > -12 and z < 15:
			continue
		_spawn_coin(Vector3(x, 1.15, z), 1)
	for i in range(5):
		_spawn_coin(Vector3(randf_range(-12,12), 1.5, randf_range(-15,-22)), 5)

func _spawn_coin(pos: Vector3, value: int) -> void:
	var area := Area3D.new()
	area.position = pos
	area.add_to_group("spin_coins")
	area.set_meta("base_y", pos.y)
	area.set_meta("value", value)
	var shape_node := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.8
	shape_node.shape = shape
	area.add_child(shape_node)
	var coin := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.48
	cylinder.bottom_radius = 0.48
	cylinder.height = 0.16
	coin.mesh = cylinder
	coin.rotation_degrees.x = 90
	coin.material_override = _material(Color(1.0, 0.78, 0.12), 0.75)
	area.add_child(coin)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.72, 0.12)
	glow.light_energy = 0.45
	glow.omni_range = 3
	area.add_child(glow)
	area.body_entered.connect(_on_coin_body_entered.bind(area))
	add_child(area)

func _on_coin_body_entered(body: Node3D, area: Area3D) -> void:
	if body == player and is_instance_valid(area):
		var value: int = area.get_meta("value", 1)
		var multiplier: float = float(expansion.call("get_coin_multiplier")) if expansion else 1.0
		var earned := maxi(1, int(round(float(value * power) * float(multiplier))))
		coins += earned
		total_coins += earned
		quest_progress += 1
		if expansion:
			expansion.call("on_coin_collected", earned)
		combo_count += 1
		combo_timer = 2.0
		area.queue_free()
		_play_pickup()
		_update_hud()
		if quest_progress >= quest_target:
			coins += quest_reward
			quest_progress = 0
			_show_message("QUEST COMPLETE! +%d BONUS COINS" % quest_reward)
		elif combo_count >= 5:
			_show_message("✦ %d COIN COMBO! +%d" % [combo_count, earned])
		else:
			_show_message("+%d COINS!" % earned)
		_save_game()

func _build_hud() -> void:
	hud = CanvasLayer.new()
	hud.name = "HUD"
	add_child(hud)
	var top := HBoxContainer.new()
	top.position = Vector2(18, 14)
	top.add_theme_constant_override("separation", 12)
	hud.add_child(top)
	coins_label = _make_label("🪙 0", 25)
	top.add_child(coins_label)
	gems_label = _make_label("  💎 0", 25)
	top.add_child(gems_label)
	level_label = _make_label("LEVEL 1", 17)
	level_label.anchor_left = 1
	level_label.anchor_right = 1
	level_label.offset_left = -125
	level_label.offset_right = -18
	level_label.offset_top = 18
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hud.add_child(level_label)
	var world_label := _make_label("EMERALD ISLE", 15)
	world_label.name = "WorldName"
	world_label.anchor_left = 0.5
	world_label.anchor_right = 0.5
	world_label.offset_left = -120
	world_label.offset_right = 120
	world_label.offset_top = 30
	world_label.offset_bottom = 52
	world_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(world_label)
	var title := _make_label("✦ CLICKER LEGENDS 3D ✦", 22)
	title.anchor_left = 0.5
	title.anchor_right = 0.5
	title.offset_left = -150
	title.offset_right = 150
	title.offset_top = 18
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(title)
	message_label = _make_label("", 23)
	message_label.anchor_left = 0.5
	message_label.anchor_right = 0.5
	message_label.offset_left = -160
	message_label.offset_right = 160
	message_label.offset_top = 140
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(message_label)
	joystick = JOYSTICK_SCRIPT.new()
	joystick.anchor_left = 0
	joystick.anchor_top = 1
	joystick.anchor_bottom = 1
	joystick.offset_left = 22
	joystick.offset_top = -172
	joystick.offset_right = 172
	joystick.offset_bottom = -22
	hud.add_child(joystick)
	var controls := VBoxContainer.new()
	controls.anchor_left = 1
	controls.anchor_right = 1
	controls.anchor_top = 1
	controls.anchor_bottom = 1
	controls.offset_left = -156
	controls.offset_right = -18
	controls.offset_top = -245
	controls.offset_bottom = -18
	controls.add_theme_constant_override("separation", 10)
	hud.add_child(controls)
	jump_button = _make_button("JUMP  ↑", 26)
	jump_button.custom_minimum_size = Vector2(128, 68)
	jump_button.pressed.connect(_jump)
	controls.add_child(jump_button)
	var shop_button := _make_button("🛒  SHOP", 20)
	shop_button.pressed.connect(_toggle_panel.bind("shop"))
	controls.add_child(shop_button)
	var skin_button := _make_button("🎨  SKINS", 20)
	skin_button.pressed.connect(_toggle_panel.bind("skins"))
	controls.add_child(skin_button)
	sound_button = _make_button("♫  MUSIC: ON", 16)
	sound_button.pressed.connect(_toggle_music)
	controls.add_child(sound_button)
	quest_label = _make_label("QUEST  0 / 20  •  REWARD 40", 14)
	quest_label.anchor_left = 0.5
	quest_label.anchor_right = 0.5
	quest_label.anchor_top = 1
	quest_label.anchor_bottom = 1
	quest_label.offset_left = -160
	quest_label.offset_right = 160
	quest_label.offset_top = -34
	quest_label.offset_bottom = -8
	quest_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(quest_label)
	var info := _make_label("MOVE: LEFT STICK     LOOK: DRAG RIGHT SIDE", 13)
	info.anchor_top = 1
	info.anchor_bottom = 1
	info.offset_left = 190
	info.offset_top = -34
	info.offset_right = 560
	info.offset_bottom = -8
	hud.add_child(info)
	shop_panel = _make_panel("SHOP")
	skins_panel = _make_panel("SKINS")
	_build_shop_contents()
	_build_skin_contents()

func _make_label(text_value: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text_value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_shadow_color", Color(0,0,0,0.8))
	label.add_theme_constant_override("shadow_offset_x", 2)
	label.add_theme_constant_override("shadow_offset_y", 2)
	return label

func _make_button(text_value: String, font_size: int) -> Button:
	var button := Button.new()
	button.text = text_value
	button.add_theme_font_size_override("font_size", font_size)
	button.custom_minimum_size = Vector2(128, 54)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(_play_click)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.22, 0.42, 0.94)
	style.border_color = Color(0.35, 0.78, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(15)
	button.add_theme_stylebox_override("normal", style)
	var hover := style.duplicate()
	hover.bg_color = Color(0.12, 0.38, 0.65, 1)
	button.add_theme_stylebox_override("hover", hover)
	var pressed_style := style.duplicate()
	pressed_style.bg_color = Color(0.04, 0.13, 0.27, 1)
	pressed_style.border_color = Color(1.0, 0.82, 0.3)
	button.add_theme_stylebox_override("pressed", pressed_style)
	return button

func _make_panel(heading: String) -> Panel:
	var panel := Panel.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -205
	panel.offset_right = 205
	panel.offset_top = -220
	panel.offset_bottom = 220
	panel.visible = false
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.07, 0.15, 0.97)
	style.border_color = Color(0.2, 0.72, 1.0)
	style.set_border_width_all(3)
	style.set_corner_radius_all(22)
	panel.add_theme_stylebox_override("panel", style)
	hud.add_child(panel)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override("separation", 10)
	column.add_theme_constant_override("margin_left", 18)
	column.add_theme_constant_override("margin_right", 18)
	column.add_theme_constant_override("margin_top", 14)
	column.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(column)
	var header := HBoxContainer.new()
	var label := _make_label(heading, 28)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(label)
	var close := _make_button("✕", 18)
	close.custom_minimum_size = Vector2(48, 42)
	close.pressed.connect(func(): panel.visible = false)
	header.add_child(close)
	column.add_child(header)
	return panel

func _build_shop_contents() -> void:
	var column := shop_panel.get_child(0) as VBoxContainer
	var desc := _make_label("POWER UP YOUR LEGEND", 18)
	column.add_child(desc)
	var power_button := _make_button("⚡  COIN POWER  |  BUY: %d" % (50 * power), 18)
	power_button.pressed.connect(_buy_power)
	column.add_child(power_button)
	var speed_button := _make_button("🏃  SPEED BOOST  |  BUY: %d" % (75 + int((speed - 8.0) * 35.0)), 18)
	speed_button.pressed.connect(_buy_speed)
	column.add_child(speed_button)
	var gem_button := _make_button("💎  DAILY BONUS  |  CLAIM", 18)
	gem_button.pressed.connect(_claim_bonus)
	column.add_child(gem_button)
	var note := _make_label("Collect floating coins around the island.\nMore worlds and rewards unlock as you progress!", 14)
	column.add_child(note)

func _build_skin_contents() -> void:
	var column := skins_panel.get_child(0) as VBoxContainer
	column.add_child(_make_label("CHOOSE YOUR CHARACTER LOOK", 15))
	for i in range(SKIN_NAMES.size()):
		var button := _make_button("%s  |  %s" % [SKIN_NAMES[i], "EQUIPPED" if i == selected_skin else ("OWNED" if owned_skins[i] else "BUY  %d" % (100 + i * 75))], 17)
		button.add_theme_color_override("font_color", SKIN_COLORS[i])
		button.pressed.connect(_select_skin.bind(i))
		column.add_child(button)

func _toggle_panel(which: String) -> void:
	shop_panel.visible = which == "shop" and not shop_panel.visible
	skins_panel.visible = which == "skins" and not skins_panel.visible

func _buy_power() -> void:
	var cost := 50 * power
	if coins >= cost:
		coins -= cost
		power += 1
		if expansion:
			expansion.call("on_upgrade_bought")
		_play_purchase()
		_update_hud()
		_show_message("COIN POWER LEVEL %d!" % power)
		_save_game()
	else:
		_show_message("NEED %d COINS!" % cost)

func _buy_speed() -> void:
	var cost := 75 + int((speed - 8.0) * 35.0)
	if coins >= cost:
		coins -= cost
		speed += 1.5
		if expansion:
			expansion.call("on_upgrade_bought")
		_play_purchase()
		_update_hud()
		_show_message("SPEED UPGRADED!")
		_save_game()
	else:
		_show_message("NEED %d COINS!" % cost)

func _claim_bonus() -> void:
	var today := Time.get_date_string_from_system()
	if bonus_day == today and bonus_claimed:
		_show_message("DAILY BONUS ALREADY CLAIMED!")
		return
	bonus_day = today
	bonus_claimed = true
	gems += 10
	_play_purchase()
	_update_hud()
	_show_message("+10 GEMS! DAILY REWARD")
	_save_game()

func _select_skin(index: int) -> void:
	if not owned_skins[index]:
		var cost := 100 + index * 75
		if coins < cost:
			_show_message("NEED %d COINS!" % cost)
			return
		coins -= cost
		owned_skins[index] = true
	selected_skin = index
	_apply_skin()
	_update_hud()
	_show_message("%s EQUIPPED!" % SKIN_NAMES[index])
	_play_purchase()
	_refresh_skin_buttons()
	_save_game()

func _refresh_skin_buttons() -> void:
	var column := skins_panel.get_child(0) as VBoxContainer
	for i in range(SKIN_NAMES.size()):
		var button := column.get_child(i + 2) as Button
		button.text = "%s  |  %s" % [SKIN_NAMES[i], "EQUIPPED" if i == selected_skin else ("OWNED" if owned_skins[i] else "BUY  %d" % (100 + i * 75))]

func _jump() -> void:
	if player and player.is_on_floor():
		player.velocity.y = jump_power
		if expansion:
			expansion.call("on_jump")

func _update_hud() -> void:
	if coins_label:
		coins_label.text = "🪙 %s" % _format_number(coins)
		gems_label.text = "💎 %s" % _format_number(gems)
	if level_label:
		level_label.text = "LEVEL %d" % (1 + int(sqrt(float(total_coins) / 100.0)))
	if quest_label:
		quest_label.text = "QUEST  %d / %d  •  REWARD %d" % [quest_progress, quest_target, quest_reward]

func _format_number(value: int) -> String:
	if value >= 1000000:
		return "%.1fM" % (float(value) / 1000000.0)
	if value >= 1000:
		return "%.1fK" % (float(value) / 1000.0)
	return str(value)

func _show_message(text_value: String) -> void:
	message_label.text = text_value
	var timer := get_tree().create_timer(1.7)
	timer.timeout.connect(func():
		if is_instance_valid(message_label):
			message_label.text = ""
	)


func _setup_audio() -> void:
	music_player = AudioStreamPlayer.new()
	music_player.volume_db = -13.0
	add_child(music_player)
	sfx_player = AudioStreamPlayer.new()
	sfx_player.volume_db = -3.0
	add_child(sfx_player)
	music_player.stream = _make_music()
	if music_enabled:
		music_player.play()

func _make_tone(frequency: float, duration: float, volume: float) -> AudioStreamWAV:
	var rate := 22050
	var count := int(rate * duration)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in range(count):
		var t := float(i) / float(rate)
		var envelope := minf(1.0, t * 45.0) * pow(maxf(0.0, 1.0 - t / duration), 1.5)
		var sample := sin(TAU * frequency * t) * envelope * volume
		bytes.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	return stream

func _make_music() -> AudioStreamWAV:
	var rate := 22050
	var notes := [261.63, 329.63, 392.0, 329.63, 293.66, 349.23, 440.0, 349.23, 261.63, 329.63, 392.0, 523.25, 440.0, 392.0, 349.23, 293.66]
	var note_len := 0.34
	var count := int(rate * note_len * notes.size())
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in range(count):
		var t := float(i) / float(rate)
		var idx := int(t / note_len) % notes.size()
		var local_t := fmod(t, note_len)
		var freq: float = notes[idx]
		var envelope := minf(1.0, local_t * 16.0) * (0.72 + 0.28 * sin(PI * local_t / note_len))
		var sample := (sin(TAU * freq * t) * 0.10 + sin(TAU * freq * 0.5 * t) * 0.045 + sin(TAU * notes[(idx + 4) % notes.size()] * 0.5 * t) * 0.025) * envelope
		bytes.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.data = bytes
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = count
	return stream

func _play_click() -> void:
	if sfx_enabled and sfx_player:
		sfx_player.stream = _make_tone(620.0, 0.075, 0.18)
		sfx_player.play()

func _play_pickup() -> void:
	if sfx_enabled and sfx_player:
		sfx_player.stream = _make_tone(880.0 + float(quest_progress % 5) * 90.0, 0.14, 0.24)
		sfx_player.play()

func _play_purchase() -> void:
	if sfx_enabled and sfx_player:
		sfx_player.stream = _make_tone(1046.5, 0.2, 0.26)
		sfx_player.play()

func _toggle_music() -> void:
	music_enabled = not music_enabled
	if music_enabled:
		if music_player and not music_player.playing:
			music_player.play()
	elif music_player:
		music_player.stop()
	if sound_button:
		sound_button.text = "♫  MUSIC: ON" if music_enabled else "♫  MUSIC: OFF"

func _save_game() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("game", "coins", coins)
	cfg.set_value("game", "gems", gems)
	cfg.set_value("game", "total_coins", total_coins)
	cfg.set_value("game", "power", power)
	cfg.set_value("game", "speed", speed)
	cfg.set_value("game", "selected_skin", selected_skin)
	cfg.set_value("game", "owned_skins", owned_skins)
	cfg.set_value("game", "bonus_day", bonus_day)
	cfg.set_value("game", "bonus_claimed", bonus_claimed)
	cfg.set_value("game", "quest_progress", quest_progress)
	cfg.set_value("audio", "music_enabled", music_enabled)
	cfg.set_value("audio", "sfx_enabled", sfx_enabled)
	cfg.save("user://clicker_legends_save.cfg")

func _load_game() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://clicker_legends_save.cfg") != OK:
		return
	coins = maxi(0, int(cfg.get_value("game", "coins", 0)))
	gems = maxi(0, int(cfg.get_value("game", "gems", 0)))
	total_coins = maxi(0, int(cfg.get_value("game", "total_coins", 0)))
	power = clampi(int(cfg.get_value("game", "power", 1)), 1, 999)
	speed = clampf(float(cfg.get_value("game", "speed", 8.0)), 4.0, 30.0)
	selected_skin = clampi(int(cfg.get_value("game", "selected_skin", 0)), 0, SKIN_NAMES.size() - 1)
	owned_skins = cfg.get_value("game", "owned_skins", [true, false, false, false, false, false])
	if owned_skins.size() != SKIN_NAMES.size():
		owned_skins = [true, false, false, false, false, false]
	bonus_day = str(cfg.get_value("game", "bonus_day", ""))
	bonus_claimed = bool(cfg.get_value("game", "bonus_claimed", false))
	quest_progress = clampi(int(cfg.get_value("game", "quest_progress", 0)), 0, quest_target - 1)
	music_enabled = bool(cfg.get_value("audio", "music_enabled", true))
	sfx_enabled = bool(cfg.get_value("audio", "sfx_enabled", true))

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		_save_game()
