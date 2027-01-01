extends Camera3D
# =============================================================================
# 玩家视角相机：鼠标相对位移驱动（锁定模式下收到的是原始位移）。
#
# 【灵敏度公式 · 唯一实现处，M3 接输入界面】
#   瓦洛兰特约定：视角转动角度(度) = 鼠标计数 × 0.07 × 游戏内灵敏度
#   本文件把它原样照搬：radians_per_count = deg_to_rad(0.07 × valo_sens)
#   把你在瓦洛里用的灵敏度数值填进来，甩枪幅度(cm/360)就和瓦洛一致。
#
# 【朝向】yaw=0, pitch=0 → 面向世界 -Z（靶墙）。见 world.gd 文件头约定。
# =============================================================================

const VALO_YAW_DEG_PER_COUNT := 0.07
const PITCH_LIMIT_DEG := 89.0

var valo_sens := 0.15       # 默认灵敏度（设置界面可改，存档接管后此值仅作兜底）
var look_enabled := false   # 只有 PLAYING 状态为 true（由 main._apply_state 控制）
var yaw := 0.0              # 弧度
var pitch := 0.0
var touch_sens := 1.0       # 触控灵敏度倍率

func _unhandled_input(event: InputEvent) -> void:
	if not look_enabled:
		return
	if event is InputEventScreenDrag:
		var k := deg_to_rad(0.18 * valo_sens * touch_sens)
		yaw -= event.relative.x * k
		pitch = clampf(pitch - event.relative.y * k,
			deg_to_rad(-PITCH_LIMIT_DEG), deg_to_rad(PITCH_LIMIT_DEG))
		rotation = Vector3(pitch, yaw, 0.0)
	elif event is InputEventMouseMotion:
		var k := deg_to_rad(VALO_YAW_DEG_PER_COUNT * valo_sens)
		yaw -= event.relative.x * k
		pitch = clampf(pitch - event.relative.y * k,
			deg_to_rad(-PITCH_LIMIT_DEG), deg_to_rad(PITCH_LIMIT_DEG))
		rotation = Vector3(pitch, yaw, 0.0)

func reset_view() -> void:
	yaw = 0.0
	pitch = 0.0
	rotation = Vector3.ZERO   # 朝 -Z = 正对靶墙

# 把视线精确对准某个世界坐标（自动测试用来"瞄准靶心"）
func aim_at(world_pos: Vector3) -> void:
	look_at(world_pos, Vector3.UP)
	pitch = rotation.x
	yaw = rotation.y
	rotation = Vector3(pitch, yaw, 0.0)   # 抹掉可能的微小侧倾

# 准星射线方向 = 相机正前方（准星画在屏幕中心，二者天然同轴）
func forward_dir() -> Vector3:
	return -global_basis.z
