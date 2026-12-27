extends Node

var game: Node3D
var player: CharacterBody3D

func _ready() -> void:
	call_deferred("_install_fixes")

func _install_fixes() -> void:
	game = get_parent() as Node3D
	if game == null:
		return
	_add_box_collision("Island")
	_add_box_collision("Spawn platform")
	player = game.get_node_or_null("Player") as CharacterBody3D
	if player:
		player.motion_mode = CharacterBody3D.MOTION_MODE_GROUNDED
		player.up_direction = Vector3.UP
		player.floor_snap_length = 0.45
		player.floor_max_angle = deg_to_rad(50.0)
		player.safe_margin = 0.04

func _add_box_collision(mesh_name: String) -> void:
	var visual := game.get_node_or_null(mesh_name) as MeshInstance3D
	if visual == null or not (visual.mesh is BoxMesh):
		push_warning("GameplayFixes: missing box mesh: " + mesh_name)
		return
	var box := visual.mesh as BoxMesh
	var body := StaticBody3D.new()
	body.name = mesh_name.replace(" ", "") + "Collision"
	body.position = visual.position
	body.collision_layer = 1
	body.collision_mask = 1
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box.size
	collision.shape = shape
	body.add_child(collision)
	game.add_child(body)

func _physics_process(_delta: float) -> void:
	if not is_instance_valid(player):
		return
	if player.global_position.y < -8.0:
		player.global_position = Vector3(0.0, 2.0, 8.0)
		player.velocity = Vector3.ZERO
