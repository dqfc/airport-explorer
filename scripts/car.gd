class_name Car
extends CharacterBody3D
## Simple arcade car for exploring the area around the airport.

const MAX_SPEED := 45.0
const ACCEL := 9.0
const BRAKE := 18.0
const GRAVITY := 20.0

var driven := false
var speed := 0.0
var cam: Camera3D
var model: Node3D
var terrain: Terrain
var cam_yaw := 0.0


func _ready() -> void:
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.85
	cap.height = 4.4
	cs.shape = cap
	cs.rotation.x = PI / 2
	cs.position.y = 0.9
	add_child(cs)
	model = Node3D.new()
	add_child(model)
	var mb := MeshBuf.new()
	var paint := Color(0.95, 0.75, 0.1)
	mb.box(Vector3(0, 0.75, 0), Vector3(1.85, 0.7, 4.5), paint)
	mb.box(Vector3(0, 1.35, 0.25), Vector3(1.7, 0.55, 2.4), paint)
	mb.box(Vector3(0, 1.35, -0.96), Vector3(1.6, 0.48, 0.05), Color(0.1, 0.14, 0.2))
	mb.box(Vector3(0, 1.35, 1.46), Vector3(1.6, 0.48, 0.05), Color(0.1, 0.14, 0.2))
	for side in [-1.0, 1.0]:
		mb.box(Vector3(side * 0.86, 1.35, 0.25), Vector3(0.02, 0.45, 2.1), Color(0.1, 0.14, 0.2))
		for zz in [-1.45, 1.45]:
			mb.cylinder(Transform3D(Basis(Vector3.UP, PI / 2), Vector3(side * 0.85, 0.38, zz)), 0.38, 0.38, -0.14, 0.14, Color(0.08, 0.08, 0.08), 12)
	mb.box(Vector3(0, 1.72, 0.25), Vector3(0.6, 0.18, 0.3), Color(0.15, 0.15, 0.15))
	mb.box(Vector3(-0.6, 0.8, -2.26), Vector3(0.35, 0.15, 0.05), Color(1, 1, 0.85))
	mb.box(Vector3(0.6, 0.8, -2.26), Vector3(0.35, 0.15, 0.05), Color(1, 1, 0.85))
	mb.box(Vector3(-0.6, 0.85, 2.26), Vector3(0.35, 0.12, 0.05), Color(0.8, 0.05, 0.05))
	mb.box(Vector3(0.6, 0.85, 2.26), Vector3(0.35, 0.12, 0.05), Color(0.8, 0.05, 0.05))
	model.add_child(mb.to_instance(MeshBuf.vertex_color_material(false, 0.4), "Body"))
	var sign := Label3D.new()
	sign.text = "TAXI"
	sign.font_size = 32
	sign.pixel_size = 0.01
	sign.position = Vector3(0, 1.72, 0.25)
	sign.rotation.y = 0.0
	sign.position.z += 0.16
	sign.modulate = Color(0.1, 0.1, 0.1)
	model.add_child(sign)
	cam = Camera3D.new()
	cam.far = 60000.0
	cam.fov = 70.0
	cam.position = Vector3(0, 3.2, 8.5)
	cam.rotation.x = -0.18
	add_child(cam)
	floor_snap_length = 1.0
	floor_max_angle = deg_to_rad(55.0)


func _unhandled_input(event: InputEvent) -> void:
	if driven and event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam_yaw = clampf(cam_yaw - event.relative.x * 0.004, -PI, PI)


func _physics_process(delta: float) -> void:
	var throttle := 0.0
	var steer := 0.0
	if driven:
		throttle = Input.get_axis("move_back", "move_forward")
		steer = Input.get_axis("move_right", "move_left")
	if throttle > 0.0:
		speed += (ACCEL if speed >= 0.0 else BRAKE) * throttle * delta
	elif throttle < 0.0:
		speed += (BRAKE if speed > 0.0 else ACCEL * 0.6) * throttle * delta
	else:
		speed = move_toward(speed, 0.0, 4.0 * delta)
	if Input.is_action_pressed("jump") and driven:
		speed = move_toward(speed, 0.0, BRAKE * 1.5 * delta)
	speed = clampf(speed, -12.0, MAX_SPEED * (1.6 if Input.is_action_pressed("sprint") and driven else 1.0))
	var turn := steer * clampf(absf(speed) / 6.0, 0.0, 1.0) * (1.6 - clampf(absf(speed) / MAX_SPEED, 0.0, 0.9)) * signf(speed)
	rotation.y += turn * delta * 1.1
	var fwd := -transform.basis.z
	velocity.x = fwd.x * speed
	velocity.z = fwd.z * speed
	if is_on_floor():
		velocity.y = -1.0
	else:
		velocity.y -= GRAVITY * delta
	move_and_slide()
	if get_slide_collision_count() > 0 and is_on_wall():
		speed *= 0.9
	# tilt the body with the ground
	if is_on_floor():
		var n := get_floor_normal()
		var target := Basis.looking_at(fwd.slide(n).normalized(), n) if absf(fwd.dot(n)) < 0.99 else Basis.IDENTITY
		var local := transform.basis.inverse() * target
		model.basis = model.basis.slerp(local.orthonormalized(), minf(1.0, delta * 6.0))
	if terrain:
		var gh := terrain.height(global_position.x, global_position.z)
		if global_position.y < gh - 2.0:
			global_position.y = gh + 1.0
			velocity.y = 0
		global_position.x = clampf(global_position.x, -terrain.radius + 40.0, terrain.radius - 40.0)
		global_position.z = clampf(global_position.z, -terrain.radius + 40.0, terrain.radius - 40.0)
	# camera follow
	if driven:
		cam_yaw = lerpf(cam_yaw, 0.0, delta * 0.8) if absf(speed) > 3.0 else cam_yaw
		var back := Vector3(sin(cam_yaw), 0, cos(cam_yaw)) * 8.5
		cam.position = back + Vector3(0, 3.2, 0)
		cam.look_at(global_position + Vector3(0, 1.4, 0) - fwd * 2.0, Vector3.UP)
