class_name Player
extends CharacterBody3D
## First-person walker with an optional free-flying sightseeing mode.

const WALK := 4.5
const RUN := 11.0
const FLY := 70.0
const FLY_FAST := 320.0
const GRAVITY := 18.0

var head: Node3D
var cam: Camera3D
var enabled := true
var flying := false
var terrain: Terrain
var pitch := 0.0
var bob := 0.0
var radius := 0.32


func _ready() -> void:
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = radius
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	head = Node3D.new()
	head.position.y = 1.65
	add_child(head)
	cam = Camera3D.new()
	cam.near = 0.08
	cam.far = 60000.0
	cam.fov = 72.0
	head.add_child(cam)
	floor_snap_length = 0.6
	floor_max_angle = deg_to_rad(50.0)


func look_toward(dir: Vector3) -> void:
	dir.y = 0
	if dir.length_squared() > 0.001:
		rotation.y = atan2(-dir.x, -dir.z)


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s: float = Game.settings["mouse_sensitivity"]
		rotation.y -= event.relative.x * s
		pitch = clampf(pitch - event.relative.y * s, -1.5, 1.5)
		head.rotation.x = pitch


func set_flying(on: bool) -> void:
	flying = on
	collision_mask = 0 if on else 1
	velocity = Vector3.ZERO


func _physics_process(delta: float) -> void:
	if not enabled:
		return
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if flying:
		var basis := cam.global_transform.basis
		var dir := basis * Vector3(input.x, 0, input.y)
		if Input.is_action_pressed("ascend"):
			dir += Vector3.UP
		if Input.is_action_pressed("descend"):
			dir += Vector3.DOWN
		var spd := FLY_FAST if Input.is_action_pressed("sprint") else FLY
		velocity = velocity.lerp(dir.normalized() * spd if dir.length() > 0.01 else Vector3.ZERO, minf(1.0, delta * 4.0))
		global_position += velocity * delta
		if terrain:
			var gh := terrain.height(global_position.x, global_position.z)
			global_position.y = maxf(global_position.y, maxf(gh, terrain.sea_y) + 1.0)
			global_position.x = clampf(global_position.x, -terrain.radius * 1.5, terrain.radius * 1.5)
			global_position.z = clampf(global_position.z, -terrain.radius * 1.5, terrain.radius * 1.5)
		return
	var dir2 := (transform.basis * Vector3(input.x, 0, input.y))
	dir2.y = 0
	var spd2 := RUN if Input.is_action_pressed("sprint") else WALK
	var target := dir2.normalized() * spd2 * minf(1.0, input.length())
	var accel := 12.0 if is_on_floor() else 2.0
	velocity.x = lerpf(velocity.x, target.x, minf(1.0, accel * delta))
	velocity.z = lerpf(velocity.z, target.z, minf(1.0, accel * delta))
	if is_on_floor():
		if Input.is_action_just_pressed("jump"):
			velocity.y = 5.5
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	# head bob
	var hs := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and hs > 0.5:
		bob += delta * hs * 1.6
		head.position.y = 1.65 + sin(bob) * 0.035
	# never fall through the world
	if terrain:
		var gh2 := terrain.height(global_position.x, global_position.z)
		if global_position.y < gh2 - 3.0:
			global_position.y = gh2 + 0.5
			velocity = Vector3.ZERO
		if not terrain.contains(global_position.x, global_position.z, 30.0):
			global_position.x = clampf(global_position.x, -terrain.radius + 31.0, terrain.radius - 31.0)
			global_position.z = clampf(global_position.z, -terrain.radius + 31.0, terrain.radius - 31.0)
