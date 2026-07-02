extends Control
# =============================================================================
# 准星：画在屏幕正中。命中射线 = 相机正前方（也就是屏幕中心），
# 所以"准星位置"和"子弹去向"天然一致，不存在偏移问题。
# 颜色 / 长度 / 粗细 / 中心点 都是变量 —— M3 做自定义界面时直接改这些值。
# =============================================================================

var ch_color := Color(0.25, 1.0, 0.85)
var ch_length := 7.0
var ch_thickness := 2.0
var ch_gap := 4.0
var ch_dot := false
var debug := false

func _ready() -> void:
	# ⚠️ "铺满全屏"必须在 add_child 之前由创建方设置（见 main._build_ui）。
	#   在这里(进场之后)设置会错过初始排版，控件保持 0×0 → 准星画在零空间里
	#   （2026-07-02 踩过的真坑）。这里只负责不拦截鼠标。
	mouse_filter = Control.MOUSE_FILTER_IGNORE   # 绝不拦截鼠标（保证按钮永远点得到）

func _draw() -> void:
	if debug:
		print("[DBG-CH] _draw 被调用 size=", size, " visible_in_tree=", is_visible_in_tree())
	var c := size / 2.0
	var g := ch_gap
	var l := ch_length
	draw_line(c + Vector2(g, 0), c + Vector2(g + l, 0), ch_color, ch_thickness)
	draw_line(c - Vector2(g, 0), c - Vector2(g + l, 0), ch_color, ch_thickness)
	draw_line(c + Vector2(0, g), c + Vector2(0, g + l), ch_color, ch_thickness)
	draw_line(c - Vector2(0, g), c - Vector2(0, g + l), ch_color, ch_thickness)
	if ch_dot:
		draw_circle(c, maxf(ch_thickness * 0.75, 1.0), ch_color)

func refresh() -> void:
	queue_redraw()
