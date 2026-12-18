class_name PlayScreen
extends Control
## 探索画面。手描きレイアウト案（UI.png）の3列に合わせている。
##   左：いま向き合っている敵（名前・仮絵・HP）と出来事のログ
##   中：ステータスと雨の時計／マップ／コマンド（アイテム・投げる・アーカイブ・足踏み・持ち物・十字キー）
##   右：ユメ（状態で表情が変わる）、カケラと能力

signal story(e: Dictionary)  # 会話・クリア・倒れた・能力完成 を main へ伝える
signal open_archive

const DIR_KEYS := {
	KEY_W: Vector2i(0, -1), KEY_X: Vector2i(0, 1), KEY_A: Vector2i(-1, 0), KEY_D: Vector2i(1, 0),
	KEY_Q: Vector2i(-1, -1), KEY_E: Vector2i(1, -1), KEY_Z: Vector2i(-1, 1), KEY_C: Vector2i(1, 1),
	KEY_UP: Vector2i(0, -1), KEY_DOWN: Vector2i(0, 1), KEY_LEFT: Vector2i(-1, 0), KEY_RIGHT: Vector2i(1, 0),
	KEY_KP_8: Vector2i(0, -1), KEY_KP_2: Vector2i(0, 1), KEY_KP_4: Vector2i(-1, 0), KEY_KP_6: Vector2i(1, 0),
	KEY_KP_7: Vector2i(-1, -1), KEY_KP_9: Vector2i(1, -1), KEY_KP_1: Vector2i(-1, 1), KEY_KP_3: Vector2i(1, 1),
}

var game: Game
var audio: Audio
var map: MapView
var active := false
var selected := 0
var _buffered := {}
var _focus_enemy := -1
var _grace_until := 0

var _enemy_name: Label
var _enemy_img: TextureRect
var _enemy_info: Label
var _enemy_hp: ProgressBar
var _log: Label
var _status: Label
var _hp_bar: ProgressBar
var _state_label: Label
var _clock: Control
var _items: Array[Button] = []
var _item_desc: Label
var _yume_img: TextureRect
var _side: Label
var _hide_btn: Button
var _debug_label: Label
var _tex := {}
## 段階表示する部品のまとまり（名前 → 部品の配列）。名前は Game.ui_unlocked() と同じ
var _parts := {}
## 光らせているボタン（チュートリアルで「次に押すもの」）と、光が消える条件
var _glow: Array = []
var _glow_until := ""
var _glow_steps := 0
var _dpad: Array = []
var _archive_btn: Button
var _stairs_btn: Button
var debug := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := TextureRect.new()
	bg.texture = load("res://assets/img/bg/ui_bg.jpg")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.modulate = Color(0.35, 0.35, 0.4)
	add_child(bg)
	for k in ["tsutsuki", "nozokime", "aketagari", "mizukage", "yume_normal", "yume_confused", "yume_dying", "yume_trauma"]:
		_tex[k] = load("res://assets/img/chars/%s.png" % k)

	# ── 左列 ──
	var nb := UiKit.panel(self, Rect2(20, 20, 380, 72))
	_enemy_name = UiKit.label(nb, Vector2(18, 12), "", 34)
	_enemy_img = UiKit.paper_card(self, Rect2(20, 104, 380, 330))
	var ib := UiKit.panel(self, Rect2(20, 446, 380, 150))
	_parts["enemy"] = [nb, _enemy_img.get_parent(), ib]
	_enemy_hp = _bar(ib, Rect2(16, 14, 348, 18), Color(1, 0.45, 0.4))
	_enemy_info = UiKit.label(ib, Vector2(16, 42), "", 19, Color(0.8, 0.82, 0.86))
	_enemy_info.size = Vector2(348, 100)
	_enemy_info.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	var lb := UiKit.panel(self, Rect2(20, 608, 380, 452))
	UiKit.label(lb, Vector2(16, 8), "ログ", 18, Color(0.6, 0.62, 0.7))
	_log = UiKit.label(lb, Vector2(16, 38), "", 20)
	_log.size = Vector2(348, 400)
	_log.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_parts["log"] = [lb]

	# ── 中央 ──
	var sb := UiKit.panel(self, Rect2(420, 20, 1080, 86))
	_status = UiKit.label(sb, Vector2(18, 6), "", 26)
	_hp_bar = _bar(sb, Rect2(360, 14, 380, 24), Color(0.5, 0.9, 0.6))
	_state_label = UiKit.label(sb, Vector2(18, 46), "", 20, Color(0.8, 0.82, 0.9))
	_clock = Control.new()
	_clock.position = Vector2(990, 4)
	_clock.size = Vector2(78, 78)
	_clock.draw.connect(_draw_clock)
	sb.add_child(_clock)
	_parts["clock"] = [_clock]

	var mf := UiKit.panel(self, Rect2(420, 114, 1080, 744))
	map = MapView.new()
	map.position = Vector2(20, 8)
	map.font = get_theme_default_font()
	map.tex_floor = load("res://assets/img/bg/floor_tile_gray.png")
	map.tex_floor_color = load("res://assets/img/bg/floor_tile.png")  # カケラで戻ってくる「色のある床」
	map.tex_bg = load("res://assets/img/bg/dungeon_bg.jpg")
	mf.add_child(map)

	var cb := UiKit.panel(self, Rect2(420, 866, 1080, 194))
	UiKit.button(cb, Rect2(14, 14, 170, 78), "使う [U]").pressed.connect(func(): _do({"type": "use", "index": selected}))
	UiKit.button(cb, Rect2(194, 14, 170, 78), "投げる [T]").pressed.connect(func(): _do({"type": "throw", "index": selected}))
	_archive_btn = UiKit.button(cb, Rect2(14, 102, 170, 78), "アーカイブ\n[Tab]", 20)
	_archive_btn.pressed.connect(func(): _open_archive())
	_parts["archive"] = [_archive_btn]
	UiKit.button(cb, Rect2(194, 102, 170, 78), "足踏み [S]").pressed.connect(func(): _do({"type": "wait"}))
	for i in 8:
		var b := UiKit.button(cb, Rect2(378 + (i / 4) * 222, 10 + (i % 4) * 40, 214, 36), "", 18)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func(): _select(i))
		_items.append(b)
	_item_desc = UiKit.label(cb, Vector2(828, 160), "", 15, Color(0.7, 0.72, 0.8))
	_item_desc.size = Vector2(240, 30)
	_item_desc.visible = false
	# 十字キー（WASDの手描き案に合わせ、斜めも押せる3×3）
	var keys := [["Q", Vector2i(-1, -1)], ["W", Vector2i(0, -1)], ["E", Vector2i(1, -1)],
		["A", Vector2i(-1, 0)], ["S", Vector2i.ZERO], ["D", Vector2i(1, 0)],
		["Z", Vector2i(-1, 1)], ["X", Vector2i(0, 1)], ["C", Vector2i(1, 1)]]
	for k in 9:
		var b := UiKit.button(cb, Rect2(842 + (k % 3) * 76, 8 + (k / 3) * 60, 70, 56), keys[k][0], 22)
		var d: Vector2i = keys[k][1]
		b.pressed.connect(func(): _do({"type": "wait"} if d == Vector2i.ZERO else {"type": "move", "dir": d}))
		if d != Vector2i.ZERO:
			_dpad.append(b)

	# ── 右列 ──
	var yb := UiKit.panel(self, Rect2(1520, 20, 380, 72))
	UiKit.label(yb, Vector2(18, 12), "ユメ", 34)
	_yume_img = UiKit.paper_card(self, Rect2(1520, 104, 380, 470))
	_parts["yume"] = [yb, _yume_img.get_parent()]
	var rb := UiKit.panel(self, Rect2(1520, 586, 380, 474))
	_side = UiKit.label(rb, Vector2(16, 10), "", 20)
	_side.size = Vector2(348, 340)
	_side.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_stairs_btn = UiKit.button(rb, Rect2(14, 356, 170, 50), "階段 [Enter]", 19)
	_stairs_btn.pressed.connect(func(): _do({"type": "descend"}))
	_hide_btn = UiKit.button(rb, Rect2(194, 356, 170, 50), "かくれんぼ [H]", 19)
	_hide_btn.pressed.connect(func(): _do({"type": "hide"}))
	UiKit.label(rb, Vector2(16, 416), "Shift+方向：向きだけ変える　F1：デバッグ", 15, Color(0.55, 0.57, 0.65))

	_debug_label = UiKit.label(self, Vector2(440, 120), "", 18, Color(1, 0.9, 0.3))


func _bar(parent: Control, rect: Rect2, col: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.position = rect.position
	b.size = rect.size
	b.show_percentage = false
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.1, 0.1, 0.12)
	bg.border_color = Color(0.7, 0.7, 0.75, 0.6)
	bg.set_border_width_all(2)
	var fg := StyleBoxFlat.new()
	fg.bg_color = col
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	parent.add_child(b)
	return b


func bind(g: Game) -> void:
	game = g
	map.game = g
	map.snap_all()
	selected = 0
	_focus_enemy = -1
	_set_glow([], "")
	# 新しいゲームでは、まだ出していない部品をいったん隠す（出すときは、ふっと表示）
	for k in _parts:
		for c in _parts[k]:
			c.visible = g.ui_unlocked(k)
			c.modulate.a = 1.0
	refresh()


# ───────── 操作 ─────────

func _unhandled_key_input(ev: InputEvent) -> void:
	if not active or not ev.is_pressed():
		return
	var k := (ev as InputEventKey).keycode
	var handled := true
	if DIR_KEYS.has(k):
		var d: Vector2i = DIR_KEYS[k]
		if Input.is_key_pressed(KEY_SHIFT):
			_do({"type": "turn", "dir": d})
		else:
			_do({"type": "move", "dir": d})
	elif k == KEY_S or k == KEY_SPACE or k == KEY_KP_5:
		_do({"type": "wait"})
	elif k >= KEY_1 and k <= KEY_8:
		_select(k - KEY_1)
	elif k == KEY_U:
		_do({"type": "use", "index": selected})
	elif k == KEY_T:
		_do({"type": "throw", "index": selected})
	elif k == KEY_ENTER or k == KEY_KP_ENTER:
		_do({"type": "descend"})
	elif k == KEY_H:
		_do({"type": "hide"})
	elif k == KEY_TAB:
		if game.ui_unlocked("archive"):
			_open_archive()
	elif k == KEY_F1:
		debug = not debug
		map.debug_reveal = debug
		refresh()
	elif debug and _debug_key(k):
		pass
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


## デバッグモード（桜井：調整の試行回数を増やす仕組み）
func _debug_key(k: int) -> bool:
	match k:
		KEY_F2:
			game.player.hp = game.player.max_hp
		KEY_F3:
			for id in DB.fragment_ids():
				game.fragments[id] = true
			game.say("［デバッグ］カケラを全部持たせた")
		KEY_F4:
			game.player.pos = game.level.stairs
			_do({"type": "descend"})
		KEY_F5:
			DB.reload()
			game.say("［デバッグ］balance.json を読み直した")
		KEY_F6:
			game.floor_turn = game.rain_limit() - 2
			game.say("［デバッグ］雨の上限の直前へ")
		_:
			return false
	refresh()
	return true


func _open_archive() -> void:
	if active:
		audio.sfx("map_menu")
		open_archive.emit()


func _select(i: int) -> void:
	if i < game.player.inventory.size():
		selected = i
		audio.sfx("map_menu", 1.2)
	refresh()


func _do(a: Dictionary) -> void:
	if not active or game.state != Game.State.PLAY:
		return
	if Time.get_ticks_msec() < _grace_until:
		return  # 会話を閉じた直後の押しっぱなしで、勝手に動かない
	if map.busy():
		_buffered = a  # 先行入力：演出中に押されたら、終わってすぐ実行する
		return
	var used := game.act(a)
	if not used and a.type in ["use", "throw", "descend", "hide"]:
		audio.sfx("cancel")  # 押して何も起きない、を作らない
	if a.type in ["use", "throw"] and selected >= game.player.inventory.size():
		selected = maxi(0, game.player.inventory.size() - 1)
	_drain()
	refresh()


func _process(_delta: float) -> void:
	if not _buffered.is_empty() and not map.busy() and active:
		var a := _buffered
		_buffered = {}
		_do(a)
	# 次に押すボタンを、ゆっくり明滅させる
	if not _glow.is_empty():
		var k := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * 4.0)
		for b in _glow:
			b.self_modulate = Color.WHITE.lerp(Color(2.4, 2.0, 0.6), k)
	if active:
		_clock.queue_redraw()


func _drain() -> void:
	for e in game.take_events():
		map.on_event(e)
		match e.type:
			"step":
				audio.footstep()
				if _glow_until == "walk":
					_glow_steps += 1
					if _glow_steps >= 3:
						_set_glow([], "")
			"attack":
				if not e.get("enemy", false):
					_focus_enemy = map._id_at(e.to)
					tutorial_pressed("attack")
				else:
					_focus_enemy = map._id_at(e.from)
			"hit":
				if e.who == "player":
					audio.sfx("enemy_attack")
				else:
					audio.sfx("player_attack" if e.dmg > 0 else "miss")
			"throw":
				audio.sfx("miss", 1.3)
			"fragment":
				audio.sfx("find_kakera")
			"levelup":
				audio.sfx("skill_use", 1.4)
			"sfx":
				audio.sfx(e.name)
			"gaze":
				audio.sfx("skill_use", 0.7)
			"rain":
				audio.rain(0.6 if e.level == "heavy" else 0.9)
				if e.level == "storm":
					audio.bgm("rain")
			"floor":
				audio.rain(0.25)
				audio.bgm("explore")
				map.floor_tint = Color(1, 1, 1).lerp(Color(0.62, 0.64, 0.68), game.floor_no / 3.0)
				tutorial_pressed("descend")
			"tutorial":
				_on_tutorial(e.id)
				story.emit(e)
			"talk", "clear", "dead", "ability", "trace":
				story.emit(e)


# ───────── チュートリアル：次に押すボタンを光らせる ─────────

func _on_tutorial(id: String) -> void:
	match id:
		"walk":
			_set_glow(_dpad, "walk")  # 3歩あるいたら消える
		"fight":
			_set_glow(_dpad, "attack")  # 1回攻撃したら消える
		"kakera":
			_set_glow([_archive_btn], "archive")  # アーカイブを開いたら消える
		"rain":
			_set_glow([_stairs_btn], "descend")  # 階段を登ったら消える
		_:
			_set_glow([], "")


func _set_glow(btns: Array, until: String) -> void:
	for b in _glow:
		b.self_modulate = Color.WHITE
	_glow = btns
	_glow_until = until
	_glow_steps = 0


## 光らせていたボタンが押されたら、光を消す
func tutorial_pressed(what: String) -> void:
	if _glow_until == what:
		_set_glow([], "")


## まだ隠れている部品が出てよくなったら、ふっと表示する
func _update_parts() -> void:
	for k in _parts:
		var on := game.ui_unlocked(k)
		for c in _parts[k]:
			if on and not c.visible:
				c.visible = true
				c.modulate.a = 0.0
				create_tween().tween_property(c, "modulate:a", 1.0, 0.8).set_trans(Tween.TRANS_SINE)
			elif not on:
				c.visible = false


# ───────── 表示の更新 ─────────

func refresh() -> void:
	if game == null:
		return
	var g := game
	var p := g.player
	var floors := DB.floors().size()
	var need := "—"
	if p.lvl < DB.bal.level_exp.size():
		need = str(int(DB.bal.level_exp[p.lvl]))
	_update_parts()
	if g.ui_unlocked("status"):
		_status.text = "灰色 %dF / %d　Lv.%d　攻撃 %d　経験 %d/%s" % [g.floor_no + 1, floors, p.lvl, p.atk, p.exp, need]
	else:
		_status.text = "灰色 %dF / %d" % [g.floor_no + 1, floors]  # チュートリアルの最初は、階だけ
	_hp_bar.max_value = p.max_hp
	_hp_bar.value = p.hp
	_hp_bar.position = Vector2(560, 50)
	_hp_bar.size = Vector2(400, 22)
	var st := []
	if p.confused > 0: st.append("こんらん（あと%d）" % p.confused)
	if g.hidden > 0: st.append("かくれんぼ（あと%d）" % g.hidden)
	var rl := g.rain_level()
	st.append({"light": "小雨", "heavy": "強い雨", "storm": "雨が来た"}[rl])
	_state_label.text = "HP %d / %d　　状態：%s" % [p.hp, p.max_hp, "・".join(st)]
	# ログ（直近6行）
	var lines := g.log.slice(maxi(0, g.log.size() - 6))
	_log.text = "\n".join(lines)
	# 持ち物
	for i in 8:
		var b := _items[i]
		if i < p.inventory.size():
			var it: Dictionary = p.inventory[i]
			var d := DB.item(it.kind)
			var name: String = d.name
			if it.kind == "wand":
				name += "（%d）" % it.charges
			if it.kind == "book" and g.abilities.has("grope"):
				name += "：" + Game.BOOK_EFFECTS[int(it.effect)]
			b.text = "%d %s" % [i + 1, name]
			b.disabled = false
			b.modulate = Color(1, 0.95, 0.7) if i == selected else Color(1, 1, 1)
		else:
			b.text = "%d" % (i + 1)
			b.disabled = true
			b.modulate = Color(1, 1, 1, 0.4)
	# 左：向き合っている敵
	var e := _pick_focus()
	if e == null:
		_enemy_name.text = "―"
		_enemy_img.texture = null
		_enemy_hp.visible = false
		_enemy_info.text = "敵の気配はない。"
	else:
		var d := DB.enemy(e.kind)
		_enemy_name.text = d.name
		_enemy_img.texture = _tex.get(d.image)
		_enemy_hp.visible = e.kind != "mizukage"
		_enemy_hp.max_value = e.max_hp
		_enemy_hp.value = e.hp
		var intent: String = {"attack": "次の一手：攻撃！", "gaze": "次の一手：視線（角に隠れる）", "move": "次の一手：近づく", "none": "まだ気づいていない"}[e.intent if e.awake or e.intent != "none" else "none"]
		_enemy_info.text = "HP %s　%s\n%s" % [str(e.hp) if e.kind != "mizukage" else "∞", intent, d.desc]
	# 右：ユメの表情（状態で変わる）
	var face := "yume_normal"
	if p.confused > 0:
		face = "yume_confused"
	elif p.hp <= p.max_hp * 0.3:
		face = "yume_dying"
	elif rl == "storm":
		face = "yume_trauma"
	_yume_img.texture = _tex[face]
	var s := "カケラ　%d / %d\n" % [g.fragments.size(), DB.fragment_ids().size()]
	for id in DB.fragment_ids():
		if g.fragments.has(id):
			s += "　◆ %s\n" % DB.fragment(id).name
	if g.ui_unlocked("archive"):  # 能力の欄は、カケラを教えてから出す
		s += "\n能力\n"
		if g.abilities.is_empty():
			s += "　（まだない。Tabで合成）\n"
		for a in DB.abilities():
			if g.abilities.has(a.id):
				s += "　★ %s\n" % a.name
	_side.text = s
	_hide_btn.visible = g.abilities.has("hide")
	_debug_label.text = "［デバッグ］F2:回復 F3:カケラ全部 F4:次の階 F5:数値読み直し F6:雨の直前　turn %d / 雨 %d" % [g.floor_turn, g.rain_limit()] if debug else ""
	_clock.queue_redraw()


func _pick_focus() -> Game.Enemy:
	var g := game
	for e in g.enemies:
		if e.id == _focus_enemy and (g.is_visible(e.pos) or debug) and e.disguise == "":
			return e
	var best: Game.Enemy = null
	var bd := 999
	for e in g.enemies:
		if e.disguise != "" or not g.is_visible(e.pos):
			continue
		var d := Game._cheb(e.pos, g.player.pos)
		if d < bd:
			bd = d
			best = e
	if best != null:
		_focus_enemy = best.id
	return best


## 雨の時計：残りターンを円で見せる（手描き案の右上の丸）
func _draw_clock() -> void:
	if game == null:
		return
	var c := Vector2(39, 39)
	var limit := game.rain_limit()
	var left := clampf(1.0 - float(game.floor_turn) / limit, 0.0, 1.0)
	var col := Color(0.6, 0.75, 0.95)
	if game.rain_level() == "heavy": col = Color(0.95, 0.75, 0.4)
	if game.rain_level() == "storm": col = Color(1, 0.35, 0.35)
	_clock.draw_circle(c, 36, Color(0, 0, 0, 0.7))
	if left > 0:
		var pts := PackedVector2Array([c])
		var n := 40
		for i in n + 1:
			var a := -PI / 2 + TAU * left * i / n
			pts.append(c + Vector2.from_angle(a) * 32)
		_clock.draw_colored_polygon(pts, Color(col, 0.55))
	_clock.draw_arc(c, 34, 0, TAU, 40, col, 3)
	_clock.draw_line(c, c + Vector2.from_angle(-PI / 2 + TAU * (1.0 - left)) * 30, Color.WHITE, 3)
	var f := get_theme_default_font()
	var txt := "雨" if left <= 0 else str(maxi(0, limit - game.floor_turn))
	var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	_clock.draw_string_outline(f, c + Vector2(-w / 2, 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color.BLACK)
	_clock.draw_string(f, c + Vector2(-w / 2, 6), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
