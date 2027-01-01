extends Node
# =============================================================================
# 主控：状态机 + 全部 UI + 存档接线 + 自动测试。
#
# 【鼠标与暂停 · 状态机铁律 —— "退不出去"死循环的根治设计】
#
#   状态          MENU    SETTINGS   PLAYING     PAUSED      RESULTS
#   鼠标          可见     可见       锁定+隐藏    可见         可见
#   tree.paused   false   false      false       true        false
#   准星          隐藏     隐藏       显示        隐藏         隐藏
#
#   1. Input.mouse_mode 只允许 _apply_state() 这一个函数改。其他任何地方禁碰。
#   2. 恢复锁定的唯一途径 = 状态切回 PLAYING（继续按钮 / ESC 切换 / 开始新局）。
#   3. 暂停时点击游戏画面：什么都不发生 —— 射击只在 PLAYING 生效，且不存在
#      "点画面重新锁鼠标"的代码路径；暂停半透明黑幕吞掉按钮之外的点击。
#
#   状态转移：MENU→PLAYING(点模式卡)  MENU↔SETTINGS(设置/返回)
#            PLAYING↔PAUSED(ESC/按钮)  PAUSED→MENU(回菜单)
#            PLAYING→RESULTS(时间到)  RESULTS→PLAYING(再来一局)/→MENU(回菜单)
# =============================================================================

enum GameState { MENU, SETTINGS, PLAYING, PAUSED, RESULTS }

const WorldScript := preload("res://scripts/world.gd")
const CameraScript := preload("res://scripts/player_camera.gd")
const TargetsScript := preload("res://scripts/targets.gd")
const CrosshairScript := preload("res://scripts/crosshair.gd")
const SaveScript := preload("res://scripts/save.gd")

const GRADE_COLORS := {
	"S": Color(1.0, 0.84, 0.25),
	"A": Color(0.35, 0.95, 0.5),
	"B": Color(0.4, 0.65, 1.0),
	"C": Color(0.8, 0.8, 0.82),
	"D": Color(0.62, 0.5, 0.5),
}
const SWATCHES: Array[String] = ["40ffd9", "4dff66", "ff3355", "ffe14d", "ffffff", "ff66cc"]

var state: GameState = GameState.MENU

var world: Node3D
var cam: Camera3D
var targets: Node3D

var settings := {}
var best := {}
var _last_summary := {}

var menu_root: Control
var settings_root: Control
var hud_root: Control
var hud_label: Label
var pause_root: Control
var results_root: Control
var crosshair: Control
var diag_label: Label
var diag_on := false

var mode_buttons := {}      # mode_id -> Button
var best_labels := {}       # mode_id -> Label
var btn_settings: Button
var btn_quit: Button
var btn_resume: Button
var btn_pause_menu: Button
var btn_again: Button
var btn_results_menu: Button
var btn_settings_back: Button
var results_title: Label
var grade_label: Label
var score_label: Label
var stats_label: Label
var pb_label: Label
var thr_label: Label
var sens_edit: LineEdit
var dpi_edit: LineEdit
var cm360_label: Label
var preview_crosshair: Control
var dot_check: CheckBox
var _swatch_buttons: Array[Button] = []
var mobile_fire: Button
var mobile_pause: Button

func _is_touch() -> bool:
	return OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()

# --- 自动测试（--autotest）---
var _autotest := false
var _at_elapsed := 0.0
var _at_steps: Array = []
var _at_fails: Array[String] = []
var _at_checks := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DisplayServer.window_set_title("瞄准特训 3D")
	_set_window_icon()
	var args := OS.get_cmdline_user_args()
	_autotest = "--autotest" in args
	diag_on = "--diag" in args
	SaveScript.test_mode = _autotest   # 测试绝不污染玩家真实存档

	world = WorldScript.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)

	cam = CameraScript.new()
	cam.position = Vector3(0, WorldScript.EYE_HEIGHT, 0)
	cam.fov = 73.74   # 垂直 FOV ≈ 瓦洛兰特 103° 水平(16:9) 等效
	cam.current = true
	world.add_child(cam)

	targets = TargetsScript.new()
	targets.cam = cam
	world.add_child(targets)
	targets.stats_changed.connect(_refresh_hud)
	targets.round_finished.connect(_on_round_finished)

	_build_ui()
	_load_save()
	_apply_state(GameState.MENU)
	if _autotest:
		_setup_autotest()

# 程序化窗口图标：画一个准星（不依赖图片资源，也就不需要编辑器导入管线）
func _set_window_icon() -> void:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.07, 0.09, 0.13, 1.0))
	var accent := Color(0.25, 1.0, 0.85)
	var c := 32
	for off in range(-2, 3):          # 线宽 5px
		for i in range(7, 22):        # 间隙 7px，臂长到 22px
			img.set_pixel(c + i, c + off, accent)
			img.set_pixel(c - i, c + off, accent)
			img.set_pixel(c + off, c + i, accent)
			img.set_pixel(c + off, c - i, accent)
	DisplayServer.set_icon(img)

# =============================================================== 存档接线
func _load_save() -> void:
	var data: Dictionary = SaveScript.load_all()
	settings = data["settings"]
	best = data["best"]
	# 阈值校准后，旧存档里的评级字母按"现行评级线"重算（分数不动，牌面诚实）
	for mode_id in best.keys():
		if TargetsScript.MODES.has(mode_id):
			best[mode_id]["grade"] = TargetsScript.grade_for(
				int(best[mode_id]["score"]), TargetsScript.MODES[mode_id]["thresholds"])
	_apply_settings()
	_refresh_best_labels()

func _persist() -> void:
	SaveScript.save_all(settings, best)

func _apply_settings() -> void:
	cam.valo_sens = float(settings["sens"])
	crosshair.ch_color = Color(str(settings["ch_color"]))
	crosshair.ch_length = float(settings["ch_len"])
	crosshair.ch_thickness = float(settings["ch_thick"])
	crosshair.ch_gap = float(settings["ch_gap"])
	crosshair.ch_dot = bool(settings["ch_dot"])
	crosshair.refresh()
	if preview_crosshair != null:
		preview_crosshair.ch_color = crosshair.ch_color
		preview_crosshair.ch_length = crosshair.ch_length
		preview_crosshair.ch_thickness = crosshair.ch_thickness
		preview_crosshair.ch_gap = crosshair.ch_gap
		preview_crosshair.ch_dot = crosshair.ch_dot
		preview_crosshair.refresh()
	_update_cm360()

	cam.touch_sens = float(settings.get("touch_sens", 1.0))
func _update_cm360() -> void:
	if cm360_label == null:
		return
	var sens := float(settings["sens"])
	var dpi := int(settings["dpi"])
	if sens <= 0.0 or dpi <= 0:
		cm360_label.text = "—"
		return
	# 瓦洛公式：每 1 鼠标计数转 0.07×灵敏度 度 → 转 360° 需要的鼠标移动距离
	var cm := 2.54 * 360.0 / (0.07 * sens * float(dpi))
	cm360_label.text = "转一圈 360° ≈ %.1f cm 鼠标移动（按 DPI %d 算）" % [cm, dpi]

func _refresh_best_labels() -> void:
	for mode_id in best_labels:
		var lbl: Label = best_labels[mode_id]
		if best.has(mode_id):
			lbl.text = "最高 %d 分 · %s" % [int(best[mode_id]["score"]), str(best[mode_id]["grade"])]
		else:
			lbl.text = "尚无记录"

# =============================================================== 状态机（唯一改鼠标处）
func _apply_state(s: GameState) -> void:
	state = s
	menu_root.visible = s == GameState.MENU
	settings_root.visible = s == GameState.SETTINGS
	hud_root.visible = s == GameState.PLAYING or s == GameState.PAUSED
	pause_root.visible = s == GameState.PAUSED
	results_root.visible = s == GameState.RESULTS
	crosshair.visible = s == GameState.PLAYING
	if mobile_fire != null:
		mobile_fire.visible = s == GameState.PLAYING
	if mobile_pause != null:
		mobile_pause.visible = s == GameState.PLAYING
	get_tree().paused = s == GameState.PAUSED
	cam.look_enabled = s == GameState.PLAYING
	if s == GameState.PLAYING and not _is_touch():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

# =============================================================== 状态转移入口
func _start_mode(mode_id: String) -> void:
	cam.reset_view()
	targets.start_round(mode_id)
	_apply_state(GameState.PLAYING)
	_refresh_hud()

func _on_resume_pressed() -> void:
	if state == GameState.PAUSED:
		_apply_state(GameState.PLAYING)

func _on_back_to_menu_pressed() -> void:
	targets.stop_and_clear()
	_apply_state(GameState.MENU)

func _on_round_finished(summary: Dictionary) -> void:
	_last_summary = summary
	var mode_id: String = summary["mode_id"]
	var score: int = summary["score"]
	var prev: int = int(best[mode_id]["score"]) if best.has(mode_id) else 0
	var is_pb := score > prev and score > 0
	if is_pb:
		best[mode_id] = {"score": score, "grade": summary["grade"]}
		_persist()
		_refresh_best_labels()
	results_title.text = "本局结束 · %s" % summary["mode_name"]
	grade_label.text = summary["grade"]
	grade_label.add_theme_color_override("font_color", GRADE_COLORS[summary["grade"]])
	score_label.text = "得分  %d" % score
	if summary["is_track"]:
		stats_label.text = "在靶时间  %.1f 秒（%d%%）" % [summary["on_time"], roundi(summary["on_pct"] * 100.0)]
	else:
		var lines := "命中  %d        射击  %d        准确率  %d%%" % [summary["hits"], summary["shots"], roundi(summary["accuracy"] * 100.0)]
		if summary["avg_kill"] > 0.0:
			var label_name := "平均反应" if mode_id == "flick" else "平均击杀间隔"
			lines += "\n%s  %.2f 秒" % [label_name, summary["avg_kill"]]
		stats_label.text = lines
	if is_pb:
		pb_label.text = "🏆 新纪录！"
		pb_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.25))
	else:
		pb_label.text = "最高分 %d（%s）" % [int(best[mode_id]["score"]), str(best[mode_id]["grade"])] if best.has(mode_id) else "本局无得分"
		pb_label.add_theme_color_override("font_color", Color(0.6, 0.65, 0.74))
	var th: Array = TargetsScript.MODES[mode_id]["thresholds"]
	thr_label.text = "评级线   S %d · A %d · B %d · C %d" % [int(th[0]), int(th[1]), int(th[2]), int(th[3])]
	_apply_state(GameState.RESULTS)

func _on_again_pressed() -> void:
	if _last_summary.has("mode_id"):
		_start_mode(_last_summary["mode_id"])

func _on_quit_pressed() -> void:
	_persist()
	get_tree().quit()

func _open_settings() -> void:
	# 打开前把全部控件同步到当前值（滑条/勾选不同步会显示假值）
	sens_edit.text = "%s" % [settings["sens"]]
	dpi_edit.text = "%d" % [int(settings["dpi"])]
	_sync_sliders()
	dot_check.set_pressed_no_signal(bool(settings["ch_dot"]))
	_update_cm360()
	_apply_state(GameState.SETTINGS)

func _close_settings() -> void:
	_persist()
	_apply_state(GameState.MENU)

# =============================================================== 输入
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE:
				match state:
					GameState.PLAYING:
						_apply_state(GameState.PAUSED)
					GameState.PAUSED:
						_apply_state(GameState.PLAYING)
					GameState.RESULTS:
						_on_back_to_menu_pressed()
					GameState.SETTINGS:
						_close_settings()
					_:
						pass
			KEY_P:
				diag_on = not diag_on
	elif event is InputEventScreenTouch and event.pressed:
		if state == GameState.PLAYING and event.position.x < get_viewport().get_visible_rect().size.x - 200:
			targets.try_shoot(cam)
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		if state == GameState.PLAYING:
			targets.try_shoot(cam)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_persist()   # 直接点关窗也不丢设置/纪录
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		# Alt+Tab 切出去自动暂停：不白烧倒计时，也顺带避免"回窗第一击误计一枪"
		if state == GameState.PLAYING:
			_apply_state(GameState.PAUSED)

# =============================================================== 每帧
func _process(delta: float) -> void:
	if state == GameState.PLAYING:
		_refresh_hud()
	if diag_label != null:
		diag_label.visible = diag_on
		if diag_on:
			diag_label.text = _diag_text()
	if _autotest:
		_autotest_tick(delta)

func _refresh_hud() -> void:
	hud_label.text = targets.hud_text()

func _diag_text() -> String:
	var win_size := DisplayServer.window_get_size()
	return "FPS %d\nRES %d x %d\nGPU %s\n渲染 %s | 状态 %s | 模式 %s | 靶 %d\n[P] 开关此角标" % [
		Engine.get_frames_per_second(),
		win_size.x, win_size.y,
		RenderingServer.get_video_adapter_name(),
		RenderingServer.get_current_rendering_method(),
		GameState.keys()[state],
		targets.mode_id,
		targets.get_target_count(),
	]

# =============================================================== UI 搭建
func _build_ui() -> void:
	var ui := CanvasLayer.new()
	ui.layer = 10
	add_child(ui)

	# ---- 准星（只在 PLAYING 显示；永不拦截鼠标）----
	crosshair = CrosshairScript.new()
	crosshair.set_anchors_preset(Control.PRESET_FULL_RECT)   # 必须在 add_child 前设
	ui.add_child(crosshair)

	# ---- HUD ----
	hud_root = Control.new()
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(hud_root)
	hud_label = Label.new()
	hud_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	hud_label.offset_top = 14.0
	hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_label.add_theme_font_size_override("font_size", 22)
	hud_label.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0))
	hud_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	hud_label.add_theme_constant_override("outline_size", 4)
	hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(hud_label)

	_build_menu(ui)
	_build_settings(ui)
	_build_pause(ui)
	_build_results(ui)

	# ---- 移动端触控按键（仅触屏设备显示）----
	if _is_touch():
		var mb := Control.new()
		mb.set_anchors_preset(Control.PRESET_FULL_RECT)
		mb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ui.add_child(mb)
		mobile_pause = Button.new()
		mobile_pause.text = "暂停"
		mobile_pause.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		mobile_pause.offset_left = -130
		mobile_pause.offset_top = 60
		mobile_pause.offset_right = -18
		mobile_pause.offset_bottom = 112
		mobile_pause.add_theme_font_size_override("font_size", 20)
		mobile_pause.pressed.connect(func():
			if state == GameState.PLAYING:
				_apply_state(GameState.PAUSED))
		mb.add_child(mobile_pause)
		mobile_fire = Button.new()
		mobile_fire.text = "开火"
		mobile_fire.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		mobile_fire.offset_left = -190
		mobile_fire.offset_top = -180
		mobile_fire.offset_right = -26
		mobile_fire.offset_bottom = -26
		mobile_fire.add_theme_font_size_override("font_size", 30)
		mobile_fire.button_down.connect(func():
			if state == GameState.PLAYING:
				targets.try_shoot(cam))
		mb.add_child(mobile_fire)

	# ---- 诊断角标（默认关，P 开关）----
	var diag_layer := CanvasLayer.new()
	diag_layer.layer = 100
	add_child(diag_layer)
	diag_label = Label.new()
	diag_label.position = Vector2(10, 10)
	diag_label.add_theme_font_size_override("font_size", 15)
	diag_label.add_theme_color_override("font_color", Color(0.35, 1.0, 0.5))
	diag_label.add_theme_color_override("font_outline_color", Color.BLACK)
	diag_label.add_theme_constant_override("outline_size", 3)
	diag_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	diag_label.visible = false
	diag_layer.add_child(diag_label)

func _build_menu(ui: CanvasLayer) -> void:
	menu_root = Control.new()
	menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_root.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(menu_root)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_root.add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	center.add_child(box)

	var title := Label.new()
	title.text = "瞄准特训 3D"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	box.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "瓦洛兰特风 · 3D 瞄准训练 · 60 秒一局"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 18)
	title.add_theme_font_size_override("font_size", 46)
	subtitle.add_theme_color_override("font_color", Color(0.62, 0.68, 0.78))
	box.add_child(subtitle)
	box.add_child(_mk_spacer(12))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 14)
	box.add_child(grid)
	for mode_id in TargetsScript.MODE_ORDER:
		var mcfg: Dictionary = TargetsScript.MODES[mode_id]
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 4)
		var b := _mk_button("%s" % mcfg["name"], true)
		b.custom_minimum_size = Vector2(330, 62)
		b.pressed.connect(_start_mode.bind(mode_id))
		cell.add_child(b)
		mode_buttons[mode_id] = b
		var sub := Label.new()
		sub.text = str(mcfg["sub"])
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub.add_theme_font_size_override("font_size", 13)
		sub.add_theme_color_override("font_color", Color(0.55, 0.6, 0.7))
		cell.add_child(sub)
		var bl := Label.new()
		bl.text = "尚无记录"
		bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bl.add_theme_font_size_override("font_size", 13)
		bl.add_theme_color_override("font_color", Color(0.85, 0.75, 0.4))
		cell.add_child(bl)
		best_labels[mode_id] = bl
		grid.add_child(cell)

	box.add_child(_mk_spacer(8))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 18)
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(bottom)
	btn_settings = _mk_button("设置", false)
	btn_settings.custom_minimum_size = Vector2(330, 54)
	btn_settings.pressed.connect(_open_settings)
	bottom.add_child(btn_settings)
	btn_quit = _mk_button("退出游戏", false)
	btn_quit.custom_minimum_size = Vector2(330, 54)
	btn_quit.pressed.connect(_on_quit_pressed)
	bottom.add_child(btn_quit)

func _build_settings(ui: CanvasLayer) -> void:
	settings_root = Control.new()
	settings_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_root.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.add_child(settings_root)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_root.add_child(center)
	var panel := _mk_panel()
	center.add_child(panel)
	var box: VBoxContainer = panel.get_child(0).get_child(0)

	var title := Label.new()
	title.text = "设置"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	box.add_child(title)

	# ---- 灵敏度 ----
	box.add_child(_mk_section("灵敏度（和瓦洛兰特同公式，填一样的数字手感就一致）"))
	var sens_row := HBoxContainer.new()
	sens_row.add_theme_constant_override("separation", 12)
	sens_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(sens_row)
	sens_row.add_child(_mk_field_label("瓦洛灵敏度"))
	sens_edit = LineEdit.new()
	sens_edit.custom_minimum_size = Vector2(110, 40)
	sens_edit.add_theme_font_size_override("font_size", 20)
	sens_edit.text_changed.connect(_on_sens_changed)
	sens_edit.focus_exited.connect(_persist)
	sens_row.add_child(sens_edit)
	sens_row.add_child(_mk_field_label("   鼠标 DPI"))
	dpi_edit = LineEdit.new()
	dpi_edit.custom_minimum_size = Vector2(110, 40)
	dpi_edit.add_theme_font_size_override("font_size", 20)
	dpi_edit.text_changed.connect(_on_dpi_changed)
	dpi_edit.focus_exited.connect(_persist)
	sens_row.add_child(dpi_edit)

	if _is_touch():
		box.add_child(_mk_slider_row("触控灵敏度", 0.2, 4.0, "touch_sens"))
	cm360_label = Label.new()
	cm360_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cm360_label.add_theme_font_size_override("font_size", 15)
	cm360_label.add_theme_color_override("font_color", Color(0.62, 0.68, 0.78))
	box.add_child(cm360_label)
	var dpi_hint := Label.new()
	dpi_hint.text = "DPI 只影响上面这行换算显示，不影响手感；手感只由灵敏度决定"
	dpi_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dpi_hint.add_theme_font_size_override("font_size", 13)
	dpi_hint.add_theme_color_override("font_color", Color(0.45, 0.5, 0.58))
	box.add_child(dpi_hint)

	# ---- 准星 ----
	box.add_child(_mk_section("准星"))
	var color_row := HBoxContainer.new()
	color_row.add_theme_constant_override("separation", 10)
	color_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(color_row)
	color_row.add_child(_mk_field_label("颜色"))
	for hex in SWATCHES:
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(40, 40)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(hex)
		sb.set_corner_radius_all(8)
		sw.add_theme_stylebox_override("normal", sb)
		var sbh: StyleBoxFlat = sb.duplicate()
		sbh.set_border_width_all(3)
		sbh.border_color = Color.WHITE
		sw.add_theme_stylebox_override("hover", sbh)
		sw.add_theme_stylebox_override("pressed", sbh)
		sw.pressed.connect(_on_swatch.bind(hex))
		color_row.add_child(sw)
		_swatch_buttons.append(sw)

	box.add_child(_mk_slider_row("长度", 2.0, 18.0, "ch_len"))
	box.add_child(_mk_slider_row("粗细", 1.0, 6.0, "ch_thick"))
	box.add_child(_mk_slider_row("间隙", 0.0, 12.0, "ch_gap"))

	var dot_row := HBoxContainer.new()
	dot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	dot_row.add_theme_constant_override("separation", 10)
	box.add_child(dot_row)
	dot_check = CheckBox.new()
	dot_check.text = "中心点"
	dot_check.add_theme_font_size_override("font_size", 18)
	dot_check.toggled.connect(_on_dot_toggled)
	dot_row.add_child(dot_check)

	var prev_center := CenterContainer.new()
	box.add_child(prev_center)
	preview_crosshair = CrosshairScript.new()
	preview_crosshair.custom_minimum_size = Vector2(110, 90)
	prev_center.add_child(preview_crosshair)

	# ---- 底部按钮 ----
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 16)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(btn_row)
	var btn_reset := _mk_button("恢复默认", false)
	btn_reset.custom_minimum_size = Vector2(200, 52)
	btn_reset.pressed.connect(_on_reset_settings)
	btn_row.add_child(btn_reset)
	btn_settings_back = _mk_button("返回菜单", true)
	btn_settings_back.custom_minimum_size = Vector2(200, 52)
	btn_settings_back.pressed.connect(_close_settings)
	btn_row.add_child(btn_settings_back)

func _build_pause(ui: CanvasLayer) -> void:
	pause_root = Control.new()
	pause_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(pause_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pause_root.add_child(center)
	var panel := _mk_panel()
	center.add_child(panel)
	var box: VBoxContainer = panel.get_child(0).get_child(0)

	var title := Label.new()
	title.text = "已暂停"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	box.add_child(title)
	var hint := Label.new()
	hint.text = "按 ESC 也可以继续"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.6, 0.65, 0.74))
	box.add_child(hint)
	box.add_child(_mk_spacer(8))
	btn_resume = _mk_button("继续", true)
	btn_resume.pressed.connect(_on_resume_pressed)
	box.add_child(btn_resume)
	btn_pause_menu = _mk_button("回菜单", false)
	btn_pause_menu.pressed.connect(_on_back_to_menu_pressed)
	box.add_child(btn_pause_menu)

func _build_results(ui: CanvasLayer) -> void:
	results_root = Control.new()
	results_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	results_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(results_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	results_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	results_root.add_child(center)
	var panel := _mk_panel()
	center.add_child(panel)
	var box: VBoxContainer = panel.get_child(0).get_child(0)

	results_title = Label.new()
	results_title.text = "本局结束"
	results_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	results_title.add_theme_font_size_override("font_size", 32)
	box.add_child(results_title)

	grade_label = Label.new()
	grade_label.text = "D"
	grade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grade_label.add_theme_font_size_override("font_size", 84)
	box.add_child(grade_label)

	score_label = Label.new()
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score_label.add_theme_font_size_override("font_size", 30)
	box.add_child(score_label)

	stats_label = Label.new()
	stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stats_label.add_theme_font_size_override("font_size", 20)
	stats_label.add_theme_color_override("font_color", Color(0.85, 0.9, 0.98))
	box.add_child(stats_label)

	pb_label = Label.new()
	pb_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pb_label.add_theme_font_size_override("font_size", 18)
	box.add_child(pb_label)

	thr_label = Label.new()
	thr_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	thr_label.add_theme_font_size_override("font_size", 14)
	thr_label.add_theme_color_override("font_color", Color(0.5, 0.56, 0.66))
	box.add_child(thr_label)

	box.add_child(_mk_spacer(8))
	btn_again = _mk_button("再来一局", true)
	btn_again.pressed.connect(_on_again_pressed)
	box.add_child(btn_again)
	btn_results_menu = _mk_button("回菜单", false)
	btn_results_menu.pressed.connect(_on_back_to_menu_pressed)
	box.add_child(btn_results_menu)

# ---- 设置控件回调 ----
func _on_sens_changed(new_text: String) -> void:
	var v := new_text.to_float()
	if v > 0.0:
		settings["sens"] = clampf(v, 0.01, 10.0)
		_apply_settings()

func _on_dpi_changed(new_text: String) -> void:
	var v := new_text.to_int()
	if v > 0:
		settings["dpi"] = clampi(v, 100, 30000)
		_apply_settings()

func _on_swatch(hex: String) -> void:
	settings["ch_color"] = hex
	_apply_settings()
	_persist()

func _on_dot_toggled(pressed: bool) -> void:
	settings["ch_dot"] = pressed
	_apply_settings()
	_persist()

func _on_reset_settings() -> void:
	var keep_best := best
	settings = SaveScript.SETTINGS_DEFAULTS.duplicate()
	best = keep_best
	sens_edit.text = "%s" % [settings["sens"]]
	dpi_edit.text = "%d" % [int(settings["dpi"])]
	_sync_sliders()
	_apply_settings()
	_persist()

var _slider_map := {}   # key -> HSlider

func _mk_slider_row(label_text: String, minv: float, maxv: float, key: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(_mk_field_label(label_text))
	var slider := HSlider.new()
	slider.min_value = minv
	slider.max_value = maxv
	slider.step = 1.0
	slider.custom_minimum_size = Vector2(260, 32)
	slider.value_changed.connect(func(v: float) -> void:
		settings[key] = v
		_apply_settings())
	slider.drag_ended.connect(func(_changed: bool) -> void: _persist())
	row.add_child(slider)
	_slider_map[key] = slider
	return row

func _sync_sliders() -> void:
	for key in _slider_map:
		_slider_map[key].set_value_no_signal(float(settings[key]))

func _mk_section(text_value: String) -> Label:
	var l := Label.new()
	l.text = "—— %s ——" % text_value
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color(0.55, 0.62, 0.75))
	return l

func _mk_field_label(text_value: String) -> Label:
	var l := Label.new()
	l.text = text_value
	l.add_theme_font_size_override("font_size", 18)
	return l

func _mk_button(btn_text: String, accent: bool) -> Button:
	var b := Button.new()
	b.text = btn_text
	b.custom_minimum_size = Vector2(340, 58)
	b.add_theme_font_size_override("font_size", 23)
	b.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	b.add_theme_color_override("font_hover_color", Color(1, 1, 1))
	b.add_theme_color_override("font_pressed_color", Color(0.9, 0.93, 1.0))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.42, 0.83) if accent else Color(0.17, 0.20, 0.26)
	sb.set_corner_radius_all(10)
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	b.add_theme_stylebox_override("normal", sb)
	var sb_h: StyleBoxFlat = sb.duplicate()
	sb_h.bg_color = sb.bg_color.lightened(0.12)
	b.add_theme_stylebox_override("hover", sb_h)
	var sb_p: StyleBoxFlat = sb.duplicate()
	sb_p.bg_color = sb.bg_color.darkened(0.18)
	b.add_theme_stylebox_override("pressed", sb_p)
	return b

func _mk_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.13, 0.94)
	sb.set_corner_radius_all(14)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.25, 0.35, 0.5, 0.6)
	p.add_theme_stylebox_override("panel", sb)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	p.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	return p

func _mk_spacer(h: float) -> Control:
	var s := Control.new()
	s.custom_minimum_size = Vector2(0, h)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s

# =============================================================== 自动测试
# ① 纯函数单元核对（计分手算例/评级边界/极端值/存档往返/甩枪距离/射线数学）
# ② UI 全流程：四个模式逐一 点卡→截图→打靶(或追踪)→强制结算→PB→回菜单，
#    小靶模式里加测 暂停→乱点(不复锁)→继续；最后设置面板改灵敏度/颜色并验证。
# 全程用独立测试存档（data_test.cfg），结束即删，不碰玩家真实数据。
func _setup_autotest() -> void:
	var vp_size := get_viewport().get_visible_rect().size
	var t := 0.4
	_at_add(t, _unit_tests)
	t += 0.6
	_at_add(t, func() -> void:
		_shot("m2_menu")
		_at_check("菜单可见", menu_root.visible)
		_at_check("八张模式卡", mode_buttons.size() == 8))
	# ---- 逐模式流程 ----
	for i in TargetsScript.MODE_ORDER.size():
		var mode_id: String = TargetsScript.MODE_ORDER[i]
		var mcfg: Dictionary = TargetsScript.MODES[mode_id]
		var is_track: bool = mcfg["type"] == "track"
		t += 0.4
		_at_add(t, func() -> void:
			_synth_click(mode_buttons[mode_id].get_global_rect().get_center()))
		t += 1.6
		_at_add(t, func() -> void:
			_shot("m2_" + mode_id)
			_at_check(mode_id + ":进入PLAYING", state == GameState.PLAYING)
			_at_check(mode_id + ":鼠标锁定", Input.mouse_mode == Input.MOUSE_MODE_CAPTURED)
			_at_check(mode_id + ":靶数=%d" % int(mcfg["count"]), targets.get_target_count() == int(mcfg["count"]))
			if mode_id != "strafes":
				# strafes 豁免：移动头允许相互交错是设计（出生间距由 _strafe_spawn_x 保证），
				# 检查时刻恰逢交叉帧会随机假警报
				_at_check(mode_id + ":靶间无粘连", targets.min_pairwise_clearance() > 0.0))
		if is_track:
			t += 0.4
			_at_add(t, func() -> void:
				cam.aim_at(targets.get_first_target_pos())
				_synth_click(Vector2(8, 8)))
			t += 0.5
			_at_add(t, func() -> void:
				_at_check("tracking:在靶时间累计>0", targets.on_time > 0.0)
				_at_check("tracking:点击不计枪数", targets.shots == 0))
		else:
			if mode_id == "switch":
				# 纪律测试：先故意打"非金色靶"，必须只费一枪、不计命中
				t += 0.4
				_at_add(t, func() -> void:
					cam.aim_at(targets.get_inactive_target_pos())
					_synth_click(Vector2(8, 8)))
				t += 0.4
				_at_add(t, func() -> void:
					_at_check("switch:打错颜色不计命中", targets.hits == 0 and targets.shots == 1))
			t += 0.4
			_at_add(t, func() -> void:
				targets.debug_shots = false
				cam.aim_at(targets.get_active_target_pos())
				_synth_click(Vector2(8, 8)))
			t += 0.4
			_at_add(t, func() -> void:
				_at_check(mode_id + ":瞄准射击命中1", targets.hits == 1)
				_at_check(mode_id + ":补靶回满", targets.get_target_count() == int(mcfg["count"])))
			if mode_id == "flick":
				t += 0.1
				_at_add(t, func() -> void:
					var d: float = targets.get_first_target_pos().distance_to(targets._last_kill_pos)
					_at_check("flick:新靶距上靶≥3m (实测%.2f)" % d, d >= 2.99))
		if mode_id == "precision":
			# ---- 暂停/防死循环回归（挑一个模式测足够）----
			t += 0.4
			_at_add(t, _synth_esc)
			t += 0.4
			_at_add(t, func() -> void:
				_shot("m2_pause")
				_at_check("暂停:面板+鼠标可见", state == GameState.PAUSED and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and pause_root.visible)
				_synth_click(Vector2(vp_size.x * 0.22, vp_size.y * 0.5)))
			t += 0.4
			_at_add(t, func() -> void:
				_at_check("暂停乱点:不复锁不消失", state == GameState.PAUSED and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and pause_root.visible)
				_synth_click(btn_resume.get_global_rect().get_center()))
			t += 0.4
			_at_add(t, func() -> void:
				_at_check("继续按钮:回到PLAYING+锁定", state == GameState.PLAYING and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED))
		t += 0.4
		_at_add(t, func() -> void:
			targets.force_finish())
		t += 0.4
		_at_add(t, func() -> void:
			_at_check(mode_id + ":结算界面", state == GameState.RESULTS)
			_at_check(mode_id + ":得分>0", int(_last_summary.get("score", -1)) > 0)
			_at_check(mode_id + ":新纪录标记", pb_label.text.contains("新纪录"))
			_at_check(mode_id + ":PB已入库", best.has(mode_id) and int(best[mode_id]["score"]) == int(_last_summary["score"])))
		if mode_id == "gridshot":
			t += 0.2
			_at_add(t, func() -> void:
				_shot("m2_results")
				_synth_click(btn_again.get_global_rect().get_center()))
			t += 0.5
			_at_add(t, func() -> void:
				_at_check("再来一局:直接开新局", state == GameState.PLAYING and targets.mode_id == "gridshot")
				targets.force_finish())
			t += 0.4
		_at_add(t + 0.01, func() -> void:
			_synth_click(btn_results_menu.get_global_rect().get_center()))
		t += 0.5
		_at_add(t, func() -> void:
			_at_check(mode_id + ":回到菜单", state == GameState.MENU))
	# ---- 设置面板 ----
	t += 0.3
	_at_add(t, func() -> void:
		_synth_click(btn_settings.get_global_rect().get_center()))
	t += 0.6
	_at_add(t, func() -> void:
		_shot("m2_settings")
		_at_check("设置:进入SETTINGS", state == GameState.SETTINGS)
		sens_edit.text = "0.4"
		sens_edit.text_changed.emit("0.4"))
	t += 0.4
	_at_add(t, func() -> void:
		_at_check("设置:灵敏度0.4已生效", absf(cam.valo_sens - 0.4) < 0.0001)
		_synth_click(_swatch_buttons[2].get_global_rect().get_center()))   # 红色
	t += 0.4
	_at_add(t, func() -> void:
		_at_check("设置:准星变红", crosshair.ch_color.to_html(false) == "ff3355")
		_synth_click(btn_settings_back.get_global_rect().get_center()))
	t += 0.5
	_at_add(t, func() -> void:
		_at_check("设置:返回菜单", state == GameState.MENU)
		var reloaded: Dictionary = SaveScript.load_all()
		_at_check("设置:灵敏度已持久化", absf(float(reloaded["settings"]["sens"]) - 0.4) < 0.0001)
		_at_check("设置:PB已持久化", reloaded["best"].has("gridshot")))
	t += 0.4
	_at_add(t, _at_finish)

func _unit_tests() -> void:
	# 计分手算例（SPEC 顶部 4 例 + 极端值 + 单调性）
	_at_check("单元:例1 160/160→16000→S恰压线", TargetsScript.click_score(160, 160) == 16000 and TargetsScript.grade_for(16000, TargetsScript.MODES["gridshot"]["thresholds"]) == "S")
	_at_check("单元:例2 50/100→2500→D", TargetsScript.click_score(50, 100) == 2500 and TargetsScript.grade_for(2500, TargetsScript.MODES["gridshot"]["thresholds"]) == "D")
	_at_check("单元:0枪0中→0分D", TargetsScript.click_score(0, 0) == 0 and TargetsScript.grade_for(0, TargetsScript.MODES["gridshot"]["thresholds"]) == "D")
	_at_check("单元:100枪100中→10000→新线下B", TargetsScript.click_score(100, 100) == 10000 and TargetsScript.grade_for(10000, TargetsScript.MODES["gridshot"]["thresholds"]) == "B")
	_at_check("单元:100枪1中→1分", TargetsScript.click_score(1, 100) == 1)
	_at_check("单元:例3 42s/60→3500→A", TargetsScript.track_score(42.0, 60.0) == 3500 and TargetsScript.grade_for(3500, TargetsScript.MODES["tracking"]["thresholds"]) == "A")
	_at_check("单元:例4 18s/60→1500→C", TargetsScript.track_score(18.0, 60.0) == 1500 and TargetsScript.grade_for(1500, TargetsScript.MODES["tracking"]["thresholds"]) == "C")
	_at_check("单元:在靶0s→0→D", TargetsScript.track_score(0.0, 60.0) == 0)
	_at_check("单元:在靶60s→5000→S", TargetsScript.track_score(60.0, 60.0) == 5000 and TargetsScript.grade_for(5000, TargetsScript.MODES["tracking"]["thresholds"]) == "S")
	_at_check("单元:在靶超时钳制5000", TargetsScript.track_score(999.0, 60.0) == 5000)
	_at_check("单元:多中不降分", TargetsScript.click_score(41, 51) >= TargetsScript.click_score(40, 51))
	var gth: Array = TargetsScript.MODES["gridshot"]["thresholds"]
	_at_check("单元:S边界通用(压线S·差1分A)", TargetsScript.grade_for(int(gth[0]), gth) == "S" and TargetsScript.grade_for(int(gth[0]) - 1, gth) == "A")
	# 阈值内部一致性 S>A>B>C>0
	for mode_id in TargetsScript.MODE_ORDER:
		var th: Array = TargetsScript.MODES[mode_id]["thresholds"]
		_at_check("单元:%s阈值降序" % mode_id, int(th[0]) > int(th[1]) and int(th[1]) > int(th[2]) and int(th[2]) > int(th[3]) and int(th[3]) > 0)
	# 存档往返（test_mode 已开 → 独立文件）
	var s := SaveScript.SETTINGS_DEFAULTS.duplicate()
	s["sens"] = 0.33
	SaveScript.save_all(s, {"flick": {"score": 777, "grade": "B"}})
	var back: Dictionary = SaveScript.load_all()
	_at_check("单元:存档往返 sens", absf(float(back["settings"]["sens"]) - 0.33) < 0.0001)
	_at_check("单元:存档往返 best", back["best"].has("flick") and int(back["best"]["flick"]["score"]) == 777)
	SaveScript.save_all(SaveScript.SETTINGS_DEFAULTS.duplicate(), {})   # 清回测试初始态
	# 甩枪最小跳距（区域内任意参考点都能找到 ≥3m 的落点）
	var far_ok := true
	for i in 30:
		var ref := Vector3(randf_range(-3.5, 3.5), randf_range(0.9, 3.3), -11.5)
		var p: Vector3 = targets._far_pos_from(ref, 3.0)
		if p.distance_to(ref) < 2.99:
			far_ok = false
	_at_check("单元:甩枪跳距30样本≥3m", far_ok)
	# 射线数学边界
	_at_check("单元:射线正中命中", TargetsScript._ray_sphere_t(Vector3.ZERO, Vector3.FORWARD, Vector3(0, 0, -10), 0.5) > 0.0)
	_at_check("单元:身后球不命中", TargetsScript._ray_sphere_t(Vector3.ZERO, Vector3.FORWARD, Vector3(0, 0, 10), 0.5) < 0.0)
	_at_check("单元:擦边1cm外不命中", TargetsScript._ray_sphere_t(Vector3.ZERO, Vector3.FORWARD, Vector3(0.51, 0, -10), 0.5) < 0.0)

func _at_add(at_time: float, action: Callable) -> void:
	_at_steps.append([at_time, action])

func _autotest_tick(delta: float) -> void:
	_at_elapsed += delta
	# 一帧最多执行一步：合成输入要下一帧才生效，卡顿帧把"点击"和"验证"
	# 挤进同一帧会读到旧状态报假失败（体检修复：while → if）
	if not _at_steps.is_empty() and _at_elapsed >= _at_steps[0][0]:
		var step: Array = _at_steps.pop_front()
		var action: Callable = step[1]
		action.call()

func _at_check(check_name: String, cond: bool) -> void:
	_at_checks += 1
	if cond:
		print("[M2-TEST] PASS  ", check_name)
	else:
		print("[M2-TEST] FAIL  ", check_name)
		_at_fails.append(check_name)

func _at_finish() -> void:
	SaveScript.delete_test_file()
	if _at_fails.is_empty():
		print("[M2-TEST] RESULT: ALL %d CHECKS PASS" % _at_checks)
		get_tree().quit(0)
	else:
		print("[M2-TEST] RESULT: %d/%d FAILED -> %s" % [_at_fails.size(), _at_checks, ", ".join(_at_fails)])
		get_tree().quit(1)

func _shot(shot_name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	var root_dir := ProjectSettings.globalize_path("res://").rstrip("/").get_base_dir()
	var path := root_dir.path_join(shot_name + ".png")
	var err := img.save_png(path)
	print("[M2-SHOT] ", shot_name, " saved=", err == OK)

# 合成一次真实的鼠标点击（走和真点击一模一样的输入管线）
func _synth_click(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	Input.parse_input_event(mm)
	var down := InputEventMouseButton.new()
	down.position = pos
	down.global_position = pos
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	Input.parse_input_event(down)
	var up := InputEventMouseButton.new()
	up.position = pos
	up.global_position = pos
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	Input.parse_input_event(up)

func _synth_esc() -> void:
	var down := InputEventKey.new()
	down.keycode = KEY_ESCAPE
	down.pressed = true
	Input.parse_input_event(down)
	var up := InputEventKey.new()
	up.keycode = KEY_ESCAPE
	up.pressed = false
	Input.parse_input_event(up)
