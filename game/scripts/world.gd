extends Node3D
# =============================================================================
# 场景静态部分：环境 / 灯光 / 房间。
#
# 【相机朝向约定 · 全项目锁死】Camera3D 前方 = 局部 -Z（Godot 官方约定）。
#   玩家出生原点、默认旋转 (0,0,0) → 面向世界 -Z = 靶墙方向。
#   ★ 铁律：一切"玩家正前方"的物体 z 坐标必须是负数。★
#
# 【空间常量唯一拥有者】墙位 / 眼高 / 靶浮空距离都定义在这里，
#   其他文件一律 preload 本脚本来读，禁止另抄一份数字。
#
# 【画面铁律】辉光 / 泛光 / 景深等后期特效全部关死（上次"画面糊"的真因）。
# =============================================================================

const TARGET_WALL_Z := -12.0        # 靶墙内表面 z
const TARGET_FLOAT_GAP := 0.5       # 靶球悬浮墙前距离（防半埋墙里）
const TARGET_Z := TARGET_WALL_Z + TARGET_FLOAT_GAP   # = -11.5
const EYE_HEIGHT := 1.6             # 玩家眼高（米）

const ROOM_HALF_W := 8.0
const ROOM_H := 6.0
const ROOM_FRONT_Z := 8.0           # 玩家身后墙 z（+Z 在背后）
const WALL_T := 0.3

func _ready() -> void:
	_build_environment()
	_build_room()

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.11, 0.13)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.7
	# 后期特效全部关死
	env.glow_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.ssr_enabled = false
	env.sdfgi_enabled = false
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -25.0, 0.0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	add_child(sun)

func _add_box(box_size: Vector3, pos: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)

func _build_room() -> void:
	var floor_c := Color(0.30, 0.32, 0.36)
	var wall_c := Color(0.52, 0.55, 0.60)
	var accent_c := Color(0.14, 0.30, 0.48)   # 靶墙深蓝：衬托红色靶球
	var room_depth := ROOM_FRONT_Z - TARGET_WALL_Z
	var room_mid_z := (ROOM_FRONT_Z + TARGET_WALL_Z) / 2.0
	# 地板 / 天花板
	_add_box(Vector3(ROOM_HALF_W * 2, WALL_T, room_depth), Vector3(0, -WALL_T / 2, room_mid_z), floor_c)
	_add_box(Vector3(ROOM_HALF_W * 2, WALL_T, room_depth), Vector3(0, ROOM_H + WALL_T / 2, room_mid_z), wall_c)
	# 靶墙（玩家正前方）
	_add_box(Vector3(ROOM_HALF_W * 2, ROOM_H, WALL_T), Vector3(0, ROOM_H / 2, TARGET_WALL_Z - WALL_T / 2), accent_c)
	# 背墙 / 左墙 / 右墙
	_add_box(Vector3(ROOM_HALF_W * 2, ROOM_H, WALL_T), Vector3(0, ROOM_H / 2, ROOM_FRONT_Z + WALL_T / 2), wall_c)
	_add_box(Vector3(WALL_T, ROOM_H, room_depth), Vector3(-ROOM_HALF_W - WALL_T / 2, ROOM_H / 2, room_mid_z), wall_c)
	_add_box(Vector3(WALL_T, ROOM_H, room_depth), Vector3(ROOM_HALF_W + WALL_T / 2, ROOM_H / 2, room_mid_z), wall_c)
