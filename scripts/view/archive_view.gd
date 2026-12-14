class_name ArchiveView
extends Control
## アーカイブ（図鑑）。開いている間ゲームは止まる（ARC-01）。
## 左：カケラの一覧（持っている／未入手と入手ヒント）、右：能力のページ（必要なカケラ・効果のヒント）。
## 1〜6キーかクリックでカケラを選び、Enterか「組み合わせる」で合成（ARC-04）。

signal closed
signal crafted(ability_id: String)

var game: Game
var audio: Audio
var _picked: Array = []
var _frag_buttons: Array[Button] = []
var _pages: Label
var _msg: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var p := UiKit.panel(self, Rect2(160, 70, 1600, 940))
	UiKit.label(p, Vector2(30, 16), "アーカイブ", 40, Color(1, 0.95, 0.8))
	UiKit.label(p, Vector2(330, 30), "カケラを3つ選んで、能力を作る。順番は問わない。外れてもカケラは失われない。", 20, Color(0.7, 0.72, 0.8))
	UiKit.label(p, Vector2(30, 84), "カケラ", 26)
	for i in 6:
		var b := UiKit.button(p, Rect2(30, 124 + i * 110, 700, 100), "", 21)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func(): _toggle(i))
		_frag_buttons.append(b)
	UiKit.label(p, Vector2(770, 84), "能力", 26)
	_pages = UiKit.label(p, Vector2(770, 124), "", 20)
	_pages.size = Vector2(800, 680)
	_pages.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	UiKit.button(p, Rect2(770, 820, 300, 90), "組み合わせる\n[Enter]", 24).pressed.connect(_craft)
	UiKit.button(p, Rect2(1090, 820, 200, 90), "閉じる\n[Tab / Esc]", 20).pressed.connect(close)
	_msg = UiKit.label(p, Vector2(30, 800), "", 22, Color(1, 0.9, 0.6))
	_msg.size = Vector2(700, 120)
	_msg.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY


func open() -> void:
	_picked.clear()
	_msg.text = ""
	visible = true
	refresh()


func close() -> void:
	visible = false
	audio.sfx("cancel")
	closed.emit()


func _toggle(i: int) -> void:
	var id: String = DB.fragment_ids()[i]
	if not game.fragments.has(id):
		audio.sfx("cancel")
		return
	if _picked.has(id):
		_picked.erase(id)
	elif _picked.size() < 3:
		_picked.append(id)
	audio.sfx("map_menu")
	refresh()


func _craft() -> void:
	var r := game.craft(_picked)
	_msg.text = r.msg
	if r.ok:
		_picked.clear()
		refresh()
		visible = false
		crafted.emit(r.ability)
	else:
		audio.sfx("cancel")
		refresh()


func refresh() -> void:
	var ids := DB.fragment_ids()
	for i in ids.size():
		var id: String = ids[i]
		var f := DB.fragment(id)
		var b := _frag_buttons[i]
		if game.fragments.has(id):
			b.text = "%d　◆ %s%s" % [i + 1, f.name, "　［選択中］" if _picked.has(id) else ""]
			b.modulate = Color(1, 0.92, 0.6) if _picked.has(id) else Color(1, 1, 1)
		else:
			b.text = "%d　◇ ？？？\n　　入手のヒント：%s" % [i + 1, f.hint]
			b.modulate = Color(0.7, 0.7, 0.75)
	var s := ""
	for a in DB.abilities():
		var made: bool = game.abilities.has(a.id)
		if a.get("secret", false) and not made:
			s += "★ ？？？\n　ヒント：%s\n　必要なカケラ：？？？・？？？・？？？\n\n" % a.hint
			continue
		var need := []
		for r in a.recipe:
			var n: String = DB.fragment(r).name
			need.append(("【%s】" % n) if game.fragments.has(r) else n)
		if made:
			s += "★ %s（完成）\n　%s\n　「%s」\n\n" % [a.name, a.effect, a.line]
		else:
			s += "☆ %s\n　ヒント：%s\n　必要なカケラ：%s\n\n" % [a.name, a.hint, "・".join(need)]
	_pages.text = s + "【】は持っているカケラ"


func _unhandled_key_input(ev: InputEvent) -> void:
	if not visible or not ev.is_pressed() or ev.is_echo():
		return
	var k := (ev as InputEventKey).keycode
	if k >= KEY_1 and k <= KEY_6:
		_toggle(k - KEY_1)
	elif k == KEY_ENTER or k == KEY_KP_ENTER:
		_craft()
	elif k == KEY_TAB or k == KEY_ESCAPE:
		close()
	get_viewport().set_input_as_handled()
