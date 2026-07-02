extends Node3D
# =============================================================================
# 靶管理器 + 八模式逻辑 + 计分评级。
#
# 【显示 = 判定 同源铁律】每个靶只有一份数据 {pos, radius}：
#   显示用它，命中判定也用它。改任何一处 = 两处同时变。
# 【补靶兜底铁律】每个物理帧检查存活靶数 < 应有数 → 立刻补足，不依赖回调链。
# 【命中判定】从相机位置沿正前方发射线，逐靶 ray-sphere 相交，取最近。纯数学。
#
# =============================================================================
# 【计分 SPEC —— 先手算核对，再写实现；实现必须和这里逐字一致】
#
# 通用：accuracy = clamp( hits / shots, 0, 1 )（shots=0 时 accuracy=0）。
#   clamp 是防御钳：正常永远 hits≤shots，万一实现出 bug 也不放大分数。
# 评级：阈值数组 [S,A,B,C] 降序，score >= 阈值即得该级，低于 C 为 D。
# 靶距：所有模式的靶都在玩家正前方 11.5m 的靶墙上（阈值按此距离校准）。
#
# 阈值校准：点击类按真实玩家实测数据锚定（早期版本按"60 秒 30-45 中"想当然，
#   实测证明低估真实 FPS 玩家杀速约 4 倍）。梯度设计 S=巅峰状态目标、
#   A≈0.75S、B≈0.5S、C≈0.25S；各模式按机制相对推（移动靶/强制甩枪杀速
#   低于静态靶）。欢迎按你自己的实测改 MODES 表里的 thresholds。
#
# 靶径对齐：靶大小对齐 Kovaak 原版场景数据（社区 dump：github.com/fvolpe83/Scenarios）。
#   1w6t TE/small 原版靶=30cm 球；大号原版（1.2m 药丸@4 倍距离）换算成视角后
#   与 small 版同为 ≈1.7° —— "视角角度"才是原版的设计不变量，本项目按角度对齐：
#   特训四项收进 1.7°-2.0° 小靶级别；precision 对齐「1w6t extra small」微靶级
#   （16cm 球=标准球的 53%，同一张地图上的数据、无距离假设）。
#
# 点击类模式：
#   score = round( hits × 100 × accuracy )
#   ★手算例1：hits=160, shots=160 → acc=1.0 → 160×100×1.0 = 16000
#             → gridshot 阈值[16000,12000,8000,4000] → 16000≥16000 → S（恰压线）
#   ★手算例2：hits=50, shots=100 → acc=0.5 → 50×100×0.5 = 2500 → <4000 → D
#   单调性：hits 越多分越高；同 hits 下 accuracy 越高分越高。
#
# 追踪 tracking（不点击；把准星保持在移动球上）：
#   on_pct = clamp( on_target_time / round_seconds, 0, 1 )
#   score  = round( on_pct × 5000 )
#   ★手算例3：on=42s/60s → 0.70 → 3500 → 阈值[4250,3500,2500,1500] → ≥3500 → A
#   ★手算例4：on=18s/60s → 0.30 → 1500 → ≥1500 → C
#
# 展示统计（不进分数）：flick 显示"平均反应"（靶出现→被击杀均值）；
# 其余点击模式显示"平均击杀间隔"；tracking 显示"在靶率%"。
# （计分公式经独立核算：算术 / 评级边界 / 单调性 / 极端值全部 PASS。）
#
# 模式对标瓦洛社区标准训练单：六目标=Kovaak 经典 1wall6targets、爆头横移=
# Strafing 类、微甩微调=Small Flicks 类、双靶切换=Target Switch 类（打错
# 颜色按纪律计脱靶）。
# =============================================================================

signal stats_changed
signal round_finished(summary: Dictionary)

const WorldScript := preload("res://scripts/world.gd")

const MODE_ORDER: Array[String] = ["gridshot", "sixshot", "tracking", "strafes", "flick", "smallflicks", "precision", "switch"]
const MODES := {
	"gridshot": {
		"name": "定点爆头", "sub": "Gridshot · 3 常驻靶", "type": "click", "spawn": "scatter",
		"count": 3, "radius": 0.45, "round": 60.0,
		"thresholds": [16000, 12000, 8000, 4000],
	},
	"sixshot": {
		# 靶径对齐 Kovaak 1w6t TE/small 原版配置（30cm 球·约 1.7° 视角）：
		# 换算到本项目 11.5m 靶墙 = 半径 0.17m（2026-07-02 从原版 .sce 文件实测）
		"name": "六目标", "sub": "1w6t 经典 · 6 常驻靶", "type": "click", "spawn": "scatter",
		"count": 6, "radius": 0.17, "round": 60.0,
		"thresholds": [15000, 11250, 7500, 3750],
	},
	"tracking": {
		"name": "追踪", "sub": "Tracking · 准星贴住移动球", "type": "track", "spawn": "center",
		"count": 1, "radius": 0.5, "round": 60.0, "speed": 3.0,
		"thresholds": [4250, 3500, 2500, 1500],
	},
	"strafes": {
		# 收进"小靶级别"（1.9°，移动靶留一点余量）——对齐特训科目真实靶感
		"name": "爆头横移", "sub": "Strafing · 爆头线上的移动头", "type": "click", "spawn": "strafe",
		"count": 2, "radius": 0.19, "round": 60.0,
		"thresholds": [4400, 3300, 2200, 1100],
	},
	"flick": {
		"name": "甩枪", "sub": "Flick · 单靶大跨度", "type": "click", "spawn": "far",
		"count": 1, "radius": 0.4, "round": 60.0, "min_jump": 3.0,
		"thresholds": [9000, 6750, 4500, 2250],
	},
	"smallflicks": {
		# 收进"小靶级别"（1.8°）——微甩科目原版就是小点靶
		"name": "微甩微调", "sub": "Small Flicks · 准星附近快速修正", "type": "click", "spawn": "near",
		"count": 1, "radius": 0.18, "round": 60.0,
		"thresholds": [9000, 6750, 4500, 2250],
	},
	"precision": {
		# 靶径对齐 Kovaak「1w6t extra small」微靶级（16cm 球，=标准球的 53%，
		# 同一张 square_1wall 地图上的原版数据，无距离假设）→ 本墙 11.5m = 半径 0.09
		"name": "小靶精准", "sub": "Microshot · 3 常驻微靶", "type": "click", "spawn": "scatter",
		"count": 3, "radius": 0.09, "round": 60.0,
		"thresholds": [8000, 6000, 4000, 2000],
	},
	"switch": {
		# 收进"小靶级别"（2.0°，切换科目稍大便于读金色）——原版 1wall 2targets
		# switch 的靶(36cm 宽窄药丸)也在同一角度级别
		"name": "双靶切换", "sub": "Switch · 只打金色靶", "type": "click", "spawn": "scatter",
		"count": 2, "radius": 0.20, "round": 60.0, "switch_active": true,
		"thresholds": [6400, 4800, 3200, 1600],
	},
}

# 爆头横移参数：靶心在"爆头线"（略低于眼高 1.6），像真人 AD 走位一样随机变向
const STRAFE_HEAD_Y := 1.55
const STRAFE_SPEED := 2.6

# 靶位分布（gridshot / sixshot / precision / switch）
# 墙面区域内连续随机撒点（对齐 Kovaak 原版做法，不用可背板的固定网格）。
# ⚠️ 防粘连铁律：任意两靶表面空隙 ≥ SCATTER_GAP，由 _scatter_pos() 负责保证。
const SCATTER_GAP := 0.35
# 连续靶位范围（flick / tracking 用）
const FREE_X_MIN := -3.5
const FREE_X_MAX := 3.5
const FREE_Y_MIN := 0.9
const FREE_Y_MAX := 3.3

var cam: Camera3D                     # main 注入，追踪判定和射击共用
var mode_id := "gridshot"
var running := false
var round_seconds := 60.0
var round_elapsed := 0.0
var round_time_left := 0.0
var shots := 0
var hits := 0
var kill_intervals: Array[float] = []   # 每靶 出现→击杀 秒数
var on_time := 0.0                      # tracking 在靶累计秒
var debug_shots := false

# 每个元素: {"pos": Vector3, "radius": float, "node": MeshInstance3D,
#            "cell": int(-1=非网格), "born": float}
var _targets: Array[Dictionary] = []
var _sphere_mesh: SphereMesh
var _track_mat: StandardMaterial3D      # tracking 球专属材质（在靶时提亮）
var _wander_goal := Vector3.ZERO        # tracking 游走目标点
var _hit_player: AudioStreamPlayer
var _active_i := 0                      # switch 模式：当前"金色靶"下标
var _switch_active_mat: StandardMaterial3D
var _switch_dim_mat: StandardMaterial3D

func _ready() -> void:
	_hit_player = AudioStreamPlayer.new()
	_hit_player.stream = _make_hit_sound()
	_hit_player.volume_db = -6.0
	add_child(_hit_player)

func cfg() -> Dictionary:
	return MODES[mode_id]

# ------------------------------------------------------------------ 回合控制
func start_round(p_mode_id: String, override_seconds: float = -1.0) -> void:
	assert(MODES.has(p_mode_id))
	mode_id = p_mode_id
	clear_targets()
	shots = 0
	hits = 0
	kill_intervals = []
	on_time = 0.0
	round_elapsed = 0.0
	_last_kill_pos = Vector3.INF
	round_seconds = cfg()["round"] if override_seconds <= 0.0 else override_seconds
	round_time_left = round_seconds
	# 本回合的共享球网格 + 材质（半径按模式定）
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.16, 0.28)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.16, 0.28)
	mat.emission_energy_multiplier = 1.4
	_sphere_mesh = SphereMesh.new()
	_sphere_mesh.radius = cfg()["radius"]
	_sphere_mesh.height = cfg()["radius"] * 2.0
	_sphere_mesh.material = mat
	_track_mat = mat.duplicate() if cfg()["type"] == "track" else null
	# switch 模式：金色（活动靶）/ 暗红（禁打靶）两套材质
	_active_i = 0
	if cfg().get("switch_active", false):
		_switch_active_mat = StandardMaterial3D.new()
		_switch_active_mat.albedo_color = Color(1.0, 0.8, 0.2)
		_switch_active_mat.emission_enabled = true
		_switch_active_mat.emission = Color(1.0, 0.8, 0.2)
		_switch_active_mat.emission_energy_multiplier = 2.0
		_switch_dim_mat = StandardMaterial3D.new()
		_switch_dim_mat.albedo_color = Color(0.5, 0.18, 0.24)
		_switch_dim_mat.emission_enabled = true
		_switch_dim_mat.emission = Color(0.5, 0.18, 0.24)
		_switch_dim_mat.emission_energy_multiplier = 0.3
	running = true
	stats_changed.emit()

func stop_and_clear() -> void:
	running = false
	clear_targets()

func force_finish() -> void:
	# 与自然倒计时走完全相同的收尾路径（自动测试用）
	if running:
		_finish_round()

func clear_targets() -> void:
	for t in _targets:
		t["node"].queue_free()
	_targets.clear()

func _finish_round() -> void:
	running = false
	round_time_left = 0.0
	clear_targets()
	round_finished.emit(build_summary())

# ------------------------------------------------------------------ 每帧
func _physics_process(delta: float) -> void:
	if not running:
		return
	round_elapsed += delta
	round_time_left -= delta
	if round_time_left <= 0.0:
		_finish_round()
		return
	# 兜底补靶：无论少靶原因是什么，本帧立刻补足
	while _targets.size() < int(cfg()["count"]):
		_spawn_one()

func _process(delta: float) -> void:
	if not running or _targets.is_empty():
		return
	match str(cfg()["spawn"]):
		"center":
			_process_tracking(delta)
		"strafe":
			_process_strafes(delta)
		_:
			pass

# --- 追踪模式：球匀速游走 + 统计在靶时间 ---
func _process_tracking(delta: float) -> void:
	var t := _targets[0]
	var pos: Vector3 = t["pos"]
	if pos.distance_to(_wander_goal) < 0.25:
		_wander_goal = _random_free_pos()
	var step: Vector3 = (_wander_goal - pos).normalized() * cfg()["speed"] * delta
	if step.length() > pos.distance_to(_wander_goal):
		pos = _wander_goal
	else:
		pos += step
	t["pos"] = pos                      # 数据先动
	t["node"].position = pos            # 显示跟数据（同源）
	# 在靶判定：与射击同一套 ray-sphere 数学
	var on := false
	if cam != null:
		on = _ray_sphere_t(cam.global_position, -cam.global_basis.z, pos, t["radius"]) >= 0.0
	if on:
		on_time += delta
	# 在靶视觉反馈：球提亮（只在状态变化时写材质，不每帧重写）
	if _track_mat != null:
		var energy := 2.4 if on else 1.4
		if _track_mat.emission_energy_multiplier != energy:
			_track_mat.emission_energy_multiplier = energy
	# （HUD 由 main 每帧轮询，这里不再每帧发无意义的 stats_changed 信号）

# --- 爆头横移：每个靶在爆头线上横移，随机变向变速（像真人 AD 走位）---
func _process_strafes(delta: float) -> void:
	for t in _targets:
		var pos: Vector3 = t["pos"]
		var vx: float = t["vx"]
		if round_elapsed >= float(t["flip_at"]):
			var new_speed := clampf(absf(vx) * randf_range(0.85, 1.15), 1.8, 3.4)
			vx = -new_speed if vx > 0.0 else new_speed
			t["flip_at"] = round_elapsed + randf_range(0.35, 0.9)
		pos.x += vx * delta
		if pos.x < FREE_X_MIN:
			pos.x = FREE_X_MIN
			vx = absf(vx)
		elif pos.x > FREE_X_MAX:
			pos.x = FREE_X_MAX
			vx = -absf(vx)
		t["vx"] = vx
		t["pos"] = pos                  # 数据先动
		t["node"].position = pos        # 显示跟数据（同源）

# ------------------------------------------------------------------ 生成
# 连续随机撒点：与场上现有靶保持 SCATTER_GAP 空隙；40 次采样内找不到
# 完美点位就取"离大家最远"的候选（永不死循环、退化也不重叠）
func _scatter_pos(radius: float) -> Vector3:
	var best := _random_free_pos()
	var best_clear := -INF
	for i in 40:
		var cand := _random_free_pos()
		var clear := INF
		for t in _targets:
			clear = minf(clear, cand.distance_to(t["pos"]) - (radius + t["radius"]))
		if clear >= SCATTER_GAP:
			return cand
		if clear > best_clear:
			best_clear = clear
			best = cand
	return best

# 场上任意两靶的最小表面空隙（自动测试用来验证"永不粘连"）
func min_pairwise_clearance() -> float:
	var m := INF
	for i in _targets.size():
		for j in range(i + 1, _targets.size()):
			m = minf(m, _targets[i]["pos"].distance_to(_targets[j]["pos"]) - (_targets[i]["radius"] + _targets[j]["radius"]))
	return m

func _random_free_pos() -> Vector3:
	return Vector3(randf_range(FREE_X_MIN, FREE_X_MAX), randf_range(FREE_Y_MIN, FREE_Y_MAX), WorldScript.TARGET_Z)

# flick：新靶必须离参考点足够远，逼出真甩枪（硬保证，非尽力而为）
func _far_pos_from(ref: Vector3, min_dist: float) -> Vector3:
	for i in 20:
		var cand := _random_free_pos()
		if cand.distance_to(ref) >= min_dist:
			return cand
	# 硬保证兜底：取离参考点最远的区域角落。区域 7×2.4m，任意点到最远角
	# 恒 ≥3.70m（最坏=区域正中心），所以 min_jump=3 永远可满足，绝无"假甩枪"近靶
	return Vector3(
		FREE_X_MIN if ref.x > 0.0 else FREE_X_MAX,
		FREE_Y_MIN if ref.y > (FREE_Y_MIN + FREE_Y_MAX) / 2.0 else FREE_Y_MAX,
		WorldScript.TARGET_Z)

# 爆头横移出生 x：与现存靶保持横向间距（移动中允许交错是设计，出生叠头是 bug）
func _strafe_spawn_x(radius: float) -> float:
	var best_x := randf_range(FREE_X_MIN, FREE_X_MAX)
	var best_clear := -INF
	for i in 20:
		var x := randf_range(FREE_X_MIN, FREE_X_MAX)
		var clear := INF
		for t in _targets:
			clear = minf(clear, absf(x - t["pos"].x) - (radius + t["radius"]))
		if clear >= SCATTER_GAP:
			return x
		if clear > best_clear:
			best_clear = clear
			best_x = x
	return best_x

func _spawn_one() -> void:
	var pos: Vector3
	var vx := 0.0
	match str(cfg()["spawn"]):
		"scatter":
			pos = _scatter_pos(cfg()["radius"])
		"center":
			pos = Vector3(0.0, 2.0, WorldScript.TARGET_Z)   # 追踪球从中央出发
			_wander_goal = _random_free_pos()
		"far":
			# flick：离上一靶够远，逼出大幅甩枪
			var ref := _last_kill_pos if _last_kill_pos != Vector3.INF else _random_free_pos()
			pos = _far_pos_from(ref, cfg()["min_jump"])
		"near":
			pos = _near_aim_pos()       # 微甩：出生在当前准星附近
		"strafe":
			pos = Vector3(_strafe_spawn_x(cfg()["radius"]), STRAFE_HEAD_Y, WorldScript.TARGET_Z)
			vx = STRAFE_SPEED * (1.0 if randf() < 0.5 else -1.0)
		_:
			pos = _random_free_pos()
	var mi := MeshInstance3D.new()
	mi.mesh = _sphere_mesh
	mi.position = pos
	add_child(mi)
	if cfg()["type"] == "track" and _track_mat != null:
		mi.material_override = _track_mat
	_targets.append({"pos": pos, "radius": cfg()["radius"], "node": mi,
		"born": round_elapsed, "vx": vx, "flip_at": round_elapsed + randf_range(0.35, 0.9)})
	if cfg().get("switch_active", false):
		_update_switch_visuals()

# 微甩微调：在"当前准星指向墙面的落点"附近 0.8~2.2m 出靶（钳在墙面区域内）
func _near_aim_pos() -> Vector3:
	var base := Vector3(0.0, WorldScript.EYE_HEIGHT, WorldScript.TARGET_Z)
	if cam != null:
		var d := -cam.global_basis.z
		if d.z < -0.1:   # 面向靶墙才有交点；背对时退回墙中央
			var k := (WorldScript.TARGET_Z - cam.global_position.z) / d.z
			base = cam.global_position + d * k
	var ang := randf() * TAU
	var r := randf_range(0.8, 2.2)
	var pos := base + Vector3(cos(ang) * r, sin(ang) * r, 0.0)
	pos.x = clampf(pos.x, FREE_X_MIN, FREE_X_MAX)
	pos.y = clampf(pos.y, FREE_Y_MIN, FREE_Y_MAX)
	pos.z = WorldScript.TARGET_Z
	return pos

# switch 模式：给"金色活动靶 / 暗红禁打靶"刷材质
func _update_switch_visuals() -> void:
	if not cfg().get("switch_active", false) or _targets.is_empty():
		return
	_active_i = clampi(_active_i, 0, _targets.size() - 1)
	for i in _targets.size():
		_targets[i]["node"].material_override = _switch_active_mat if i == _active_i else _switch_dim_mat

var _last_kill_pos := Vector3.INF       # flick 用：上一靶被击杀的位置

# ------------------------------------------------------------------ 射击判定
func try_shoot(p_cam: Camera3D) -> bool:
	if not running or cfg()["type"] == "track":
		return false                    # 追踪模式不计点击
	shots += 1
	var origin := p_cam.global_position
	var dir := -p_cam.global_basis.z
	var best_i := -1
	var best_t := INF
	for i in _targets.size():
		var t := _ray_sphere_t(origin, dir, _targets[i]["pos"], _targets[i]["radius"])
		if debug_shots:
			var oc: Vector3 = _targets[i]["pos"] - origin
			var proj := oc.dot(dir)
			var perp := sqrt(maxf(oc.length_squared() - proj * proj, 0.0))
			print("[DBG-SHOOT] 靶%d pos=%v proj=%.2f 偏离=%.3fm 半径=%.2f t=%.2f" % [i, _targets[i]["pos"], proj, perp, _targets[i]["radius"], t])
		if t >= 0.0 and t < best_t:
			best_t = t
			best_i = i
	var hit := best_i >= 0
	# 双靶切换纪律：打中"非金色靶"算脱靶（球不消失、不计命中，只费一枪）
	if hit and cfg().get("switch_active", false) and best_i != _active_i:
		hit = false
	if hit:
		hits += 1
		kill_intervals.append(round_elapsed - _targets[best_i]["born"])
		_last_kill_pos = _targets[best_i]["pos"]
		_targets[best_i]["node"].queue_free()
		_targets.remove_at(best_i)
		_hit_player.play()
		if cfg().get("switch_active", false):
			_active_i = 0               # 幸存那颗（原禁打靶）接棒变金
		_spawn_one()                    # 立即补（帧兜底照样在）
	if debug_shots:
		print("[DBG-SHOOT] origin=%v dir=%v 结果=%s" % [origin, dir, "命中" if hit else "未中"])
	stats_changed.emit()
	return hit

# 射线命中球体：返回距离 t（>=0 命中），未命中返回 -1
static func _ray_sphere_t(origin: Vector3, dir: Vector3, center: Vector3, radius: float) -> float:
	var oc := center - origin
	var proj := oc.dot(dir)
	if proj <= 0.0:
		return -1.0
	var perp2 := oc.length_squared() - proj * proj
	var r2 := radius * radius
	if perp2 > r2:
		return -1.0
	return proj - sqrt(r2 - perp2)

# ------------------------------------------------------------------ 计分（严格按顶部 SPEC）
static func click_score(p_hits: int, p_shots: int) -> int:
	var acc := 0.0 if p_shots == 0 else clampf(float(p_hits) / float(p_shots), 0.0, 1.0)
	return roundi(p_hits * 100.0 * acc)

static func track_score(p_on_time: float, p_round_seconds: float) -> int:
	var pct := 0.0 if p_round_seconds <= 0.0 else clampf(p_on_time / p_round_seconds, 0.0, 1.0)
	return roundi(pct * 5000.0)

static func grade_for(score: int, thresholds: Array) -> String:
	if score >= int(thresholds[0]):
		return "S"
	if score >= int(thresholds[1]):
		return "A"
	if score >= int(thresholds[2]):
		return "B"
	if score >= int(thresholds[3]):
		return "C"
	return "D"

func accuracy() -> float:
	return 0.0 if shots == 0 else clampf(float(hits) / float(shots), 0.0, 1.0)

func avg_kill_interval() -> float:
	if kill_intervals.is_empty():
		return 0.0
	var total := 0.0
	for v in kill_intervals:
		total += v
	return total / kill_intervals.size()

func build_summary() -> Dictionary:
	var is_track: bool = cfg()["type"] == "track"
	var score := track_score(on_time, round_seconds) if is_track else click_score(hits, shots)
	return {
		"mode_id": mode_id,
		"mode_name": cfg()["name"],
		"is_track": is_track,
		"hits": hits,
		"shots": shots,
		"accuracy": accuracy(),
		"avg_kill": avg_kill_interval(),
		"on_time": on_time,
		"on_pct": 0.0 if round_seconds <= 0.0 else clampf(on_time / round_seconds, 0.0, 1.0),
		"score": score,
		"grade": grade_for(score, cfg()["thresholds"]),
	}

# ------------------------------------------------------------------ 查询（HUD / 自动测试）
func hud_text() -> String:
	if cfg()["type"] == "track":
		return "时间 %.1f        在靶 %d%%" % [round_time_left, roundi((0.0 if round_elapsed <= 0.0 else on_time / round_elapsed) * 100.0)]
	return "时间 %.1f        命中 %d        准确率 %d%%" % [round_time_left, hits, roundi(accuracy() * 100.0)]

func get_target_count() -> int:
	return _targets.size()

func get_first_target_pos() -> Vector3:
	if _targets.is_empty():
		return Vector3(0.0, WorldScript.EYE_HEIGHT, WorldScript.TARGET_Z)
	return _targets[0]["pos"]

# 自动测试用：应该打的那颗（switch=金色靶；其他模式=第一颗）
func get_active_target_pos() -> Vector3:
	if _targets.is_empty():
		return Vector3(0.0, WorldScript.EYE_HEIGHT, WorldScript.TARGET_Z)
	if cfg().get("switch_active", false):
		return _targets[clampi(_active_i, 0, _targets.size() - 1)]["pos"]
	return _targets[0]["pos"]

# 自动测试用：不该打的那颗（仅 switch 有意义）
func get_inactive_target_pos() -> Vector3:
	if cfg().get("switch_active", false) and _targets.size() >= 2:
		for i in _targets.size():
			if i != _active_i:
				return _targets[i]["pos"]
	return get_active_target_pos()

# ------------------------------------------------------------------ 命中音效（代码合成，零外部文件）
func _make_hit_sound() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.08)
	var data := PackedByteArray()
	data.resize(n * 2)
	var phase := 0.0
	for i in n:
		var t := float(i) / float(n)
		var f := lerpf(950.0, 420.0, t)
		phase += TAU * f / float(rate)
		var s := int(sin(phase) * (1.0 - t) * 0.35 * 32767.0)
		data.encode_s16(i * 2, s)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav
