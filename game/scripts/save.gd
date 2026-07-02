extends RefCounted
# =============================================================================
# 存档：设置 + 各模式最高分。
# 【零残留铁律】一律存在游戏文件夹内 save\data.cfg，绝不写 user://（AppData）。
# 自动测试模式写 data_test.cfg，绝不污染玩家的真实存档。
#
# 【防丢档三件套】（2026-07-02 源码体检修复）
#   1. 原子替换：先把新档完整写进 .tmp 再改名顶替——写一半崩溃毁不掉旧档
#   2. 崩溃自愈：正主丢失但 .tmp 完整时（崩在"删旧→改名"中间），启动自动捡回
#   3. 坏档保全：文件损坏读不出时改名成 .corrupt 保留现场，绝不静默覆写销毁
#   另：载入时逐条类型体检——手改/损坏的条目直接丢弃，坏数据炸不掉启动流程
# =============================================================================

const SETTINGS_DEFAULTS := {
	"sens": 0.15,          # 默认瓦洛兰特灵敏度（在游戏「设置」里改成你自己的）
	"dpi": 1600,           # 只用于显示 cm/360，不影响手感
	"ch_color": "40ffd9",  # 准星颜色（十六进制）
	"ch_len": 7.0,
	"ch_thick": 2.0,
	"ch_gap": 4.0,
	"ch_dot": false,
}

static var test_mode := false   # 自动测试时 true → 用独立存档文件

static func _dir() -> String:
	# <AimTrainer3D>/save/
	return ProjectSettings.globalize_path("res://").rstrip("/").get_base_dir().path_join("save")

static func _path() -> String:
	return _dir().path_join("data_test.cfg" if test_mode else "data.cfg")

static func load_all() -> Dictionary:
	# 返回 {"settings": {...含全部默认键...}, "best": {mode_id: {"score": int, "grade": String}}}
	var settings := SETTINGS_DEFAULTS.duplicate()
	var best := {}
	var final := _path()
	var tmp := final + ".tmp"
	# 崩溃自愈：上次原子替换若崩在"删旧→改名"中间，正主没了但 .tmp 是完整新档
	if not FileAccess.file_exists(final) and FileAccess.file_exists(tmp):
		DirAccess.rename_absolute(tmp, final)
	var cf := ConfigFile.new()
	var err := cf.load(final)
	if err == OK:
		for key in SETTINGS_DEFAULTS:
			var v: Variant = cf.get_value("settings", key, SETTINGS_DEFAULTS[key])
			if _type_ok(v, SETTINGS_DEFAULTS[key]):
				settings[key] = v
		if cf.has_section("best"):
			for mode_id in cf.get_section_keys("best"):
				var v: Variant = cf.get_value("best", mode_id, {})
				if typeof(v) == TYPE_DICTIONARY and v.has("score") and v.has("grade") \
						and typeof(v["score"]) in [TYPE_INT, TYPE_FLOAT]:
					best[mode_id] = {"score": int(v["score"]), "grade": str(v["grade"])}
	elif FileAccess.file_exists(final):
		# 文件在但读不出 = 损坏：改名保留现场，本次用默认值起步（绝不覆写销毁证据）
		DirAccess.rename_absolute(final, final + ".corrupt")
	return {"settings": settings, "best": best}

static func _type_ok(v: Variant, ref: Variant) -> bool:
	if typeof(v) == typeof(ref):
		return true
	# 数值型互认：int/float 互换合法（例如 dpi 被存成 1600.0）
	return typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(ref) in [TYPE_INT, TYPE_FLOAT]

static func save_all(settings: Dictionary, best: Dictionary) -> bool:
	DirAccess.make_dir_recursive_absolute(_dir())
	var cf := ConfigFile.new()
	for key in settings:
		cf.set_value("settings", key, settings[key])
	for mode_id in best:
		cf.set_value("best", mode_id, best[mode_id])
	var final := _path()
	var tmp := final + ".tmp"
	if cf.save(tmp) != OK:
		return false
	# 原子替换：新档完整落盘(.tmp)之后才动旧档；中间任何一步崩溃都由 load_all 自愈
	if FileAccess.file_exists(final):
		DirAccess.remove_absolute(final)
	return DirAccess.rename_absolute(tmp, final) == OK

static func delete_test_file() -> void:
	# 自动测试收尾：连同临时/损坏残片一起清掉
	for suffix in ["", ".tmp", ".corrupt"]:
		var p := _dir().path_join("data_test.cfg" + suffix)
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
