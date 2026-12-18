class_name TalkView
extends Control
## 会話シーン（TLK）。演出は「文字とカケラの光」だけ。立ち絵は出さない（TLK-01）。
## 台本は data/talk/*.json。コードを触らずに書き換えられる（TLK-08）。
## 決定（Enter / Space / Z / クリック）で次へ。表示途中に押すと全文を出す（TLK-02）。
## Esc でいつでもスキップできる（桜井：イベントは必ずスキップでき、一時停止できる）。

signal finished(choices: Array)

const CHARS_PER_SEC := 40.0
const LIGHT_COLORS := {
	"white": Color(1.0, 0.98, 0.92),
	"orange": Color(1.0, 0.66, 0.3),
	"red": Color(1.0, 0.25, 0.22),
	"bluewhite": Color(0.72, 0.86, 1.0),
	"cold": Color(0.62, 0.78, 0.9),
}

var audio: Audio
var font_talk: Font
## true のときは探索画面の上に重ねて出す（チュートリアル用）。背景を黒く塗らず、少し暗くするだけ
var overlay := false

var _lines: Array = []
var _i := -1
var _choices: Array = []
var _alias := {}
var _typing := false
var _shown := 0.0
var _text := ""
var _cut := -1
var _busy := false  # 間（pause）やフェードの最中
var _choosing := false
var _t := 0.0

# 光の状態
var light_color := Color(0, 0, 0)
var light_bright := 0.0
var light_fx := "steady"
var _light_target_color := Color(0, 0, 0)
var _light_target_bright := 0.0
var _flicker := 1.0
var _rain_drops: Array = []

var _box: Panel
var _name: Label
var _body: Label
var _hint: Label
var _choice_box: VBoxContainer
var _flash: ColorRect
var _title: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_title = Label.new()
	_title.position = Vector2(60, 40)
	_title.add_theme_color_override("font_color", Color(1, 1, 1, 0.35))
	_title.add_theme_font_size_override("font_size", 22)
	add_child(_title)

	_box = Panel.new()
	_box.position = Vector2(260, 720)
	_box.size = Vector2(1400, 250)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.02, 0.03, 0.78)
	sb.border_color = Color(1, 1, 1, 0.22)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	_box.add_theme_stylebox_override("panel", sb)
	add_child(_box)

	_name = Label.new()
	_name.position = Vector2(36, 18)
	_name.add_theme_font_override("font", font_talk)
	_name.add_theme_font_size_override("font_size", 30)
	_name.add_theme_color_override("font_color", Color(0.95, 0.9, 0.8))
	_box.add_child(_name)

	_body = Label.new()
	_body.position = Vector2(36, 72)
	_body.size = Vector2(1330, 160)
	_body.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_body.add_theme_font_override("font", font_talk)
	_body.add_theme_font_size_override("font_size", 36)
	_box.add_child(_body)

	_hint = Label.new()
	_hint.text = "決定：次へ　Ctrl長押し：早送り　Esc：スキップ"
	_hint.position = Vector2(1300, 1030)
	_hint.add_theme_font_size_override("font_size", 18)
	_hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.3))
	add_child(_hint)

	_choice_box = VBoxContainer.new()
	_choice_box.position = Vector2(460, 420)
	_choice_box.size = Vector2(1000, 260)
	_choice_box.add_theme_constant_override("separation", 14)
	add_child(_choice_box)

	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash)

	for i in 70:
		_rain_drops.append(Vector3(randf() * 1920, randf() * 1080, randf_range(0.5, 1.0)))


func play(talk_id: String) -> void:
	var f := FileAccess.open("res://data/talk/%s.json" % talk_id, FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	play_data(data)


## 台本を直接渡して再生（能力完成時の一言など）
func play_data(data: Dictionary) -> void:
	overlay = data.get("overlay", false)
	_lines = data.lines.duplicate(true)
	_title.text = data.get("title", "")
	_i = -1
	_choices = []
	_alias = {}
	light_color = Color(0, 0, 0)
	light_bright = 0.0
	_light_target_bright = 0.0
	_box.visible = false
	_busy = false
	_choosing = false
	set_process(true)
	_clear_choices()
	var bgm: String = data.get("bgm", "talk")
	if bgm == "keep":
		pass  # 探索中の音楽をそのまま流す
	elif bgm == "rain_amb":
		audio.bgm("")
		audio.rain(0.5)
	else:
		audio.bgm(bgm)
		audio.rain(0.15)
	_next()


func _process(delta: float) -> void:
	_t += delta
	if _typing:
		var speed := CHARS_PER_SEC * (6.0 if Input.is_key_pressed(KEY_CTRL) else 1.0)
		_shown += delta * speed
		var limit := _text.length() if _cut < 0 else _cut
		_body.visible_characters = mini(int(_shown), limit)
		if int(_shown) >= limit:
			_typing = false
	elif Input.is_key_pressed(KEY_CTRL) and not _busy and not _choosing and _i >= 0:
		_next()
	# 光：目標へなめらかに寄せる
	light_color = light_color.lerp(_light_target_color, minf(1.0, delta * 3.0))
	light_bright = lerpf(light_bright, _light_target_bright, minf(1.0, delta * 2.5))
	if light_fx == "flicker" and randf() < 0.2:
		_flicker = randf_range(0.4, 1.1)
	for i in _rain_drops.size():
		var d: Vector3 = _rain_drops[i]
		d.y += delta * 900.0 * d.z
		d.x -= delta * 120.0 * d.z
		if d.y > 1080:
			d = Vector3(randf() * 2100, -20, d.z)
		_rain_drops[i] = d
	queue_redraw()


func _light_factor() -> float:
	match light_fx:
		"breathe":
			return 0.75 + 0.25 * sin(_t * 1.6)
		"pulse":
			var b := fmod(_t, 0.9)
			return 0.7 + 0.3 * (exp(-b * 9.0) + 0.6 * exp(-absf(b - 0.22) * 14.0))
		"flicker":
			return _flicker
		"tremble":
			return 0.85 + 0.15 * sin(_t * 40.0)
	return 1.0


func _draw() -> void:
	if overlay:
		# 重ね表示：マップが見えるよう、うっすら暗くするだけ。光も雨も描かない
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.02, 0.35))
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.01))
	# 雨（ごく薄く）
	for d in _rain_drops:
		draw_line(Vector2(d.x, d.y), Vector2(d.x - 10, d.y + 34), Color(0.6, 0.7, 0.85, 0.07 * d.z), 1.0)
	# カケラの光（VFX-03）
	var b := light_bright * _light_factor()
	if b <= 0.01:
		return
	var c := Vector2(960, 380)
	if light_fx == "tremble":
		c += Vector2(randf_range(-2, 2), randf_range(-2, 2))
	for i in range(14, 0, -1):
		var r := 30.0 + i * 26.0 * (0.6 + b)
		draw_circle(c, r, Color(light_color, 0.035 * b))
	var s := 26.0 + 10.0 * b
	var pts := PackedVector2Array([c + Vector2(0, -s * 1.5), c + Vector2(s * 0.8, 0), c + Vector2(0, s * 1.3), c + Vector2(-s * 0.8, 0)])
	draw_colored_polygon(pts, Color(light_color.lerp(Color.WHITE, 0.6), minf(1.0, 0.4 + b)))
	draw_circle(c, s * 0.5, Color(1, 1, 1, 0.5 * b))


func _apply_light(l: Dictionary) -> void:
	if l.has("color"):
		if l.color == "off":
			_light_target_bright = 0.0
			light_fx = "steady"
			return
		_light_target_color = LIGHT_COLORS.get(l.color, Color.WHITE)
		if light_bright < 0.02:
			light_color = _light_target_color
	if l.has("bright"):
		_light_target_bright = float(l.bright)
	elif l.has("color") and _light_target_bright < 0.05:
		_light_target_bright = 0.5
	if l.has("fx"):
		light_fx = l.fx


func _next() -> void:
	if _busy or _choosing:
		return
	_i += 1
	if _i >= _lines.size():
		_finish()
		return
	var e: Dictionary = _lines[_i]
	if e.has("light"):
		_apply_light(e.light)
	if e.has("rain"):
		audio.rain(float(e.rain))
	if e.has("sfx"):
		audio.sfx(e.sfx)
	if e.has("shake"):
		var tw := create_tween()
		for k in 6:
			tw.tween_property(_box, "position:x", 260.0 + (12 if k % 2 == 0 else -12), 0.04)
		tw.tween_property(_box, "position:x", 260.0, 0.04)
	if e.has("rename"):
		_alias[e.rename[0]] = e.rename[1]
		# 名前の表示が変わる演出：直前の話者表示が切り替わるのを見せる
		_name.text = e.rename[1]
		_body.text = ""
		_box.visible = true
		_wait(1.6)
		return
	if e.has("flash"):
		_box.visible = false
		_flash.color.a = 1.0
		create_tween().tween_property(_flash, "color:a", 0.0, 1.2)
		_wait(1.2)
		return
	if e.has("pause"):
		_box.visible = false
		_wait(float(e.pause))
		return
	if e.has("choice"):
		_show_choice(e.choice)
		return
	if e.has("narr") or e.has("say") or e.has("think") or e.has("empty"):
		_show_line(e)
		return
	_next()  # 光だけの行


func _wait(sec: float) -> void:
	_busy = true
	await get_tree().create_timer(sec).timeout
	_busy = false
	_next()


func _show_line(e: Dictionary) -> void:
	_box.visible = true
	_box.modulate.a = 1.0
	var who: String = e.get("who", "")
	who = _alias.get(who, who)
	_name.text = who
	_name.add_theme_font_size_override("font_size", 20 if e.get("small", false) else 30)
	_name.add_theme_color_override("font_color", Color(0.95, 0.9, 0.8, 0.6 if e.get("small", false) else 1.0))
	var col := Color(0.93, 0.93, 0.9)
	if e.has("narr"):
		_text = "〈" + e.narr + "〉"
		col = Color(0.62, 0.64, 0.7)
		_name.text = ""
	elif e.has("think"):
		_text = "『" + e.think + "』"
		col = Color(0.78, 0.84, 0.95)
	elif e.has("say"):
		_text = "「" + e.say + "」"
		audio.sfx("voice", randf_range(0.95, 1.05))
	else:
		_text = ""
	_body.add_theme_color_override("font_color", col)
	_body.text = _text
	_body.visible_characters = 0
	_shown = 0.0
	_cut = int(e.cut) + 1 if e.has("cut") else -1  # 「」の開き括弧ぶん +1
	_typing = true
	if e.has("hold"):
		_typing = false
		_wait(float(e.hold))
		return
	if e.get("fade", false):
		_lines[_i]["_fade_pending"] = true


func _show_choice(opts: Array) -> void:
	_choosing = true
	_clear_choices()
	for k in opts.size():
		var b := Button.new()
		b.text = "%d.  %s" % [k + 1, opts[k].text]
		b.add_theme_font_override("font", font_talk)
		b.add_theme_font_size_override("font_size", 32)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(1000, 64)
		b.pressed.connect(_choose.bind(k, opts))
		_choice_box.add_child(b)
	(_choice_box.get_child(0) as Button).grab_focus()


func _clear_choices() -> void:
	for c in _choice_box.get_children():
		c.queue_free()


func _choose(k: int, opts: Array) -> void:
	if not _choosing:
		return
	audio.sfx("map_menu")
	_choices.append(k)
	_choosing = false
	_clear_choices()
	var reply: Array = opts[k].get("reply", [])
	for j in reply.size():
		_lines.insert(_i + 1 + j, reply[j])
	_next()


func _advance_pressed() -> void:
	if _busy or _choosing:
		return
	if _typing:
		_typing = false
		_body.visible_characters = _text.length() if _cut < 0 else _cut
		return
	if _i >= 0 and _i < _lines.size() and _lines[_i].get("_fade_pending", false):
		_lines[_i].erase("_fade_pending")
		_busy = true
		var tw := create_tween()
		tw.tween_property(_box, "modulate:a", 0.0, 1.4)
		await tw.finished
		_busy = false
	_next()


func _finish() -> void:
	_box.visible = false
	set_process(false)
	finished.emit(_choices)


func skip() -> void:
	_busy = false
	_choosing = false
	_clear_choices()
	_finish()


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_advance_pressed()
		accept_event()


func _unhandled_key_input(ev: InputEvent) -> void:
	if not visible or not ev.is_pressed():
		return
	var k := (ev as InputEventKey).keycode
	if _choosing and k >= KEY_1 and k <= KEY_9:
		var idx := k - KEY_1
		if idx < _choice_box.get_child_count():
			(_choice_box.get_child(idx) as Button).pressed.emit()
		get_viewport().set_input_as_handled()
		return
	if k == KEY_ESCAPE:
		skip()
	elif not _choosing and (k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE or k == KEY_Z):
		if not ev.is_echo():
			_advance_pressed()
	get_viewport().set_input_as_handled()
