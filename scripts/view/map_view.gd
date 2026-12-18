class_name MapView
extends Control
## ダンジョンの描画。ルール（Game）は読むだけ。
## 手応えの演出（桜井：ヒットストップ → ヒットマーク → 効果音 → 画面振動）はここで出す。
##  - ヒットストップ：当たった瞬間に動きを止める（攻撃の強さで長さを変える）
##  - 受けた側を大きく、与えた側を小さく震わせる（見た目だけ。判定は動かさない）
##  - 白く光らせ、数字を飛ばし、早く消す

const T := 26  # 1マスの大きさ（px）
const MOVE_TIME := 0.07  # 1マス動く時間。遅さは罪なので短く

var game: Game
var font: Font
var tex_floor: Texture2D
## 色のある床。灰色の床の上に、color_amount の濃さで重ねる（カケラを拾うたびに色づく）
var tex_floor_color: Texture2D
var color_amount := 0.0
var tex_bg: Texture2D
var debug_reveal := false

var _disp := {}  # id → 表示位置(px)。プレイヤーは 0
var _shake := {}  # id → [強さ, 残り時間]
var _flash := {}  # id → 残り時間
var _popups: Array = []  # {pos, text, color, t}
var _projectiles: Array = []  # {from, to, t, kind}
var _beams: Array = []  # {from, to, t}
var _marks: Array = []  # ヒットマーク {pos, t, big}
var _screen_shake := 0.0
var _hitstop := 0.0
var _t := 0.0
var _drops: Array = []
var floor_tint := Color(1, 1, 1)


func _ready() -> void:
	custom_minimum_size = Vector2(Dungeon.W * T, Dungeon.H * T)
	size = custom_minimum_size
	clip_contents = true
	for i in 160:
		_drops.append(Vector3(randf() * size.x, randf() * size.y, randf_range(0.5, 1.0)))


func snap_all() -> void:
	_disp.clear()
	_shake.clear()
	_flash.clear()
	_popups.clear()
	_projectiles.clear()
	_beams.clear()
	_marks.clear()


func busy() -> bool:
	return _hitstop > 0.0 or _projectiles.size() > 0


func _cell(p: Vector2i) -> Vector2:
	return Vector2(p.x * T, p.y * T)


# ───────── 出来事から演出を作る ─────────

func on_event(e: Dictionary) -> void:
	match e.type:
		"attack":
			# 与えた側：踏み込み（小さく震える）
			var id := 0 if not e.get("enemy", false) else _id_at(e.from)
			_shake[id] = [2.0, 0.08]
		"hit":
			var dmg: int = e.dmg
			var stop := 0.05 + 0.012 * dmg  # 攻撃力×係数でヒットストップの長さ
			_hitstop = maxf(_hitstop, minf(stop, 0.16))
			var id := 0 if e.who == "player" else int(e.get("id", -1))
			_shake[id] = [5.0 + dmg * 0.6, 0.22]
			_flash[id] = 0.12
			_marks.append({"pos": _cell(e.pos) + Vector2(T, T) / 2, "t": 0.18, "big": dmg >= 6})
			var col := Color(1, 0.45, 0.4) if e.who == "player" else Color(1, 1, 0.85)
			_popups.append({"pos": _cell(e.pos) + Vector2(T / 2.0, 0), "text": str(dmg) if dmg > 0 else "効かない", "color": col, "t": 0.0})
			if e.who == "player":
				_screen_shake = maxf(_screen_shake, 6.0 + dmg * 0.5)
		"kill":
			_popups.append({"pos": _cell(e.pos) + Vector2(T / 2.0, -10), "text": "たおした", "color": Color(0.9, 0.9, 1), "t": 0.0})
			_marks.append({"pos": _cell(e.pos) + Vector2(T, T) / 2, "t": 0.3, "big": true})
		"throw":
			_projectiles.append({"from": _cell(e.from) + Vector2(T, T) / 2, "to": _cell(e.to) + Vector2(T, T) / 2, "t": 0.0, "kind": e.kind})
		"gaze":
			_beams.append({"from": _cell(e.from) + Vector2(T, T) / 2, "to": _disp.get(0, _cell(game.player.pos)) + Vector2(T, T) / 2, "t": 0.45})
			_screen_shake = maxf(_screen_shake, 4.0)
		"explode":
			_marks.append({"pos": _cell(e.pos) + Vector2(T, T) / 2, "t": 0.4, "big": true})
			_screen_shake = 12.0
		"notice":
			var en := _enemy_by_id(int(e.id))
			if en != null:
				_popups.append({"pos": _cell(en.pos) + Vector2(T / 2.0, -6), "text": "！", "color": Color(1, 0.85, 0.3), "t": 0.0})
		"warp":
			_disp.erase(0)
		"floor":
			snap_all()
			color_amount = 0.0


func _id_at(p: Vector2i) -> int:
	var e := game.enemy_at(p)
	return e.id if e != null else -1


func _enemy_by_id(id: int) -> Game.Enemy:
	for e in game.enemies:
		if e.id == id:
			return e
	return null


# ───────── 毎フレーム ─────────

func _process(delta: float) -> void:
	_t += delta
	if _hitstop > 0.0:
		_hitstop -= delta
		# ヒットストップ中も、ヒットマークと揺れは動かし続ける
		_tick_fx(delta)
		queue_redraw()
		return
	if game == null:
		return
	# 床の色づきは、目標の濃さへゆっくり寄せる（ふわっと色が戻る）
	color_amount = move_toward(color_amount, game.floor_color, delta * 0.5)
	var step := delta / MOVE_TIME * T
	_move_disp(0, _cell(game.player.pos), step)
	for e in game.enemies:
		_move_disp(e.id, _cell(e.pos), step * (1.6 if DB.enemy(e.kind).speed > 1 else 1.0))
	for p in _projectiles:
		p.t += delta / 0.14
	_projectiles = _projectiles.filter(func(p): return p.t < 1.0)
	_tick_fx(delta)
	var lv := game.rain_level()
	var spd := 1.0 if lv == "light" else (1.6 if lv == "heavy" else 2.2)
	for i in _drops.size():
		var d: Vector3 = _drops[i]
		d.y += delta * 500.0 * d.z * spd
		d.x -= delta * 80.0 * d.z * spd
		if d.y > size.y:
			d = Vector3(randf() * (size.x + 200), -10, d.z)
		_drops[i] = d
	queue_redraw()


func _move_disp(id: int, target: Vector2, step: float) -> void:
	if not _disp.has(id) or _disp[id].distance_to(target) > T * 4:
		_disp[id] = target
	else:
		_disp[id] = _disp[id].move_toward(target, step)


func _tick_fx(delta: float) -> void:
	for k in _shake.keys():
		_shake[k][1] -= delta
		if _shake[k][1] <= 0:
			_shake.erase(k)
	for k in _flash.keys():
		_flash[k] -= delta
		if _flash[k] <= 0:
			_flash.erase(k)
	for p in _popups:
		p.t += delta
	_popups = _popups.filter(func(p): return p.t < 0.7)
	for m in _marks:
		m.t -= delta
	_marks = _marks.filter(func(m): return m.t > 0)
	for b in _beams:
		b.t -= delta
	_beams = _beams.filter(func(b): return b.t > 0)
	_screen_shake = maxf(0.0, _screen_shake - delta * 40.0)


func _shake_off(id: int) -> Vector2:
	if not _shake.has(id):
		return Vector2.ZERO
	var s: Array = _shake[id]
	var amp: float = s[0] * (s[1] / 0.22)  # 大→小に収束
	return Vector2(randf_range(-amp, amp), randf_range(-amp * 0.4, amp * 0.4))


# ───────── 描画 ─────────

func _draw() -> void:
	if game == null:
		return
	var g := game
	var off := Vector2(randf_range(-_screen_shake, _screen_shake), randf_range(-_screen_shake, _screen_shake) * 0.6)
	draw_set_transform(off)
	draw_rect(Rect2(-20, -20, size.x + 40, size.y + 40), Color(0.02, 0.02, 0.025))
	if tex_bg:
		draw_texture_rect(tex_bg, Rect2(Vector2.ZERO, size), false, Color(0.32, 0.32, 0.36))
	var lv := g.level
	# 床と霧
	for y in Dungeon.H:
		for x in Dungeon.W:
			var i := Dungeon.idx(x, y)
			var r := Rect2(x * T, y * T, T, T)
			var seen := g.explored[i] == 1 or debug_reveal
			if not seen:
				draw_rect(r, Color(0, 0, 0))
				continue
			if lv.tiles[i] == Dungeon.FLOOR:
				if tex_floor:
					var src := Rect2((x % 4) * 64, (y % 4) * 64, 64, 64)
					draw_texture_rect_region(tex_floor, r, src, floor_tint)
					if tex_floor_color and color_amount > 0.0:
						draw_texture_rect_region(tex_floor_color, r, src, Color(floor_tint, color_amount))
				else:
					draw_rect(r, Color(0.4, 0.4, 0.42))
			else:
				draw_rect(r, Color(0.05, 0.05, 0.06, 0.55))
			if g.visible[i] == 0:
				draw_rect(r, Color(0, 0, 0, 0.5))
	# 壁のふち（床と接する壁の線）で足場を強調する（桜井：判定のある物を強調）
	for y in Dungeon.H:
		for x in Dungeon.W:
			if not lv.is_floor(x, y) or (g.explored[Dungeon.idx(x, y)] == 0 and not debug_reveal):
				continue
			for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
				if not lv.is_floor(x + d.x, y + d.y):
					var a := Vector2(x * T, y * T)
					var c := Color(0.75, 0.78, 0.82, 0.55)
					match d:
						Vector2i(0, -1): draw_line(a, a + Vector2(T, 0), c, 2)
						Vector2i(0, 1): draw_line(a + Vector2(0, T), a + Vector2(T, T), c, 2)
						Vector2i(-1, 0): draw_line(a, a + Vector2(0, T), c, 2)
						Vector2i(1, 0): draw_line(a + Vector2(T, 0), a + Vector2(T, T), c, 2)
	# 階段
	var st := lv.stairs
	if g.explored[Dungeon.idx(st.x, st.y)] == 1 or debug_reveal:
		var a := _cell(st)
		draw_rect(Rect2(a + Vector2(2, 2), Vector2(T - 4, T - 4)), Color(0.9, 0.85, 0.6, 0.25))
		for k in 3:
			draw_line(a + Vector2(5, 7 + k * 6), a + Vector2(T - 5, 7 + k * 6), Color(1, 0.95, 0.75), 2)
	# 少年の痕跡（足跡）
	if not g.trace.is_empty() and (g.explored[Dungeon.idx(g.trace.pos.x, g.trace.pos.y)] == 1 or debug_reveal):
		var a := _cell(g.trace.pos)
		for k in 3:
			var o := Vector2(6 + k * 6, T - 6 - k * 6)
			draw_circle(a + o, 2.6, Color(0.85, 0.85, 0.95, 0.55))
	# 落ちている物
	for it in g.items:
		if g.is_visible(it.pos) or debug_reveal:
			_draw_item_token(_cell(it.pos), it.item.kind)
	for f in g.fragment_pickups:
		if g.is_visible(f.pos) or debug_reveal:
			_draw_kakera(_cell(f.pos) + Vector2(T, T) / 2, Color(1, 1, 0.95), 1.0)
	for m in g.memory_pickups:
		if g.is_visible(m.pos) or debug_reveal:
			var col := Color(1, 0.66, 0.3) if m.id == "brother1" else Color(0.72, 0.86, 1.0)
			_draw_kakera(_cell(m.pos) + Vector2(T, T) / 2, col, 1.4)
	# 敵
	var peek := g.abilities.has("peek")
	for e in g.enemies:
		var vis := g.is_visible(e.pos) or debug_reveal
		var pos: Vector2 = _disp.get(e.id, _cell(e.pos)) + _shake_off(e.id)
		if vis:
			_draw_enemy(e, pos)
		elif peek and Game._cheb(e.pos, g.player.pos) <= int(DB.bal.peek_range):
			# のぞき見の影（VFX-02）
			draw_circle(pos + Vector2(T, T) / 2, T * 0.42, Color(0.1, 0.05, 0.2, 0.75))
			draw_arc(pos + Vector2(T, T) / 2, T * 0.42, 0, TAU, 20, Color(0.7, 0.5, 1, 0.5), 1.5)
	# 主人公
	var pp: Vector2 = _disp.get(0, _cell(g.player.pos)) + _shake_off(0)
	_draw_player(pp)
	# 投げた物
	for p in _projectiles:
		var at: Vector2 = p.from.lerp(p.to, p.t)
		draw_circle(at, 5, Color(DB.item(p.kind).color))
	# ノゾキメの視線
	for b in _beams:
		draw_line(b.from, b.to, Color(0.75, 0.5, 1, b.t * 1.8), 4)
		draw_circle(b.to, 14 * b.t * 2, Color(0.75, 0.5, 1, b.t))
	# ヒットマーク（はっきりした形＋暗い縁取りで、明るい床でも見える）
	for m in _marks:
		var r: float = (22.0 if m.big else 14.0) * (1.2 - m.t * 2.0)
		_draw_star(m.pos, r, Color(0.1, 0.05, 0.0, 0.8), 3.5)
		_draw_star(m.pos, r, Color(1, 0.95, 0.6), 2.0)
	# 雨
	var lvl := g.rain_level()
	var n := 50 if lvl == "light" else (110 if lvl == "heavy" else 160)
	var rc := Color(0.65, 0.75, 0.9, 0.18) if lvl != "storm" else Color(0.45, 0.65, 1.0, 0.3)
	for i in n:
		var d: Vector3 = _drops[i]
		draw_line(Vector2(d.x, d.y), Vector2(d.x - 4, d.y + 14 * d.z), rc, 1.0)
	# 数字
	for p in _popups:
		var y: float = p.pos.y - 26.0 * minf(1.0, p.t * 4.0)
		var a: float = 1.0 - maxf(0.0, (p.t - 0.45) / 0.25)
		var txt: String = p.text
		var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		var at := Vector2(p.pos.x - w / 2.0, y)
		draw_string_outline(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 5, Color(0, 0, 0, a))
		draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(p.color, a))
	draw_set_transform(Vector2.ZERO)


func _draw_star(c: Vector2, r: float, col: Color, w: float) -> void:
	for k in 8:
		var ang := k * PI / 4.0 + 0.3
		var len := r if k % 2 == 0 else r * 0.55
		draw_line(c + Vector2.from_angle(ang) * r * 0.2, c + Vector2.from_angle(ang) * len, col, w)


func _glyph(c: Vector2, txt: String, size_px: int, col: Color) -> void:
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	draw_string(font, c + Vector2(-w / 2.0, size_px * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, col)


func _draw_item_token(a: Vector2, kind: String) -> void:
	var d := DB.item(kind)
	var r := Rect2(a + Vector2(4, 4), Vector2(T - 8, T - 8))
	draw_rect(r, Color(0, 0, 0, 0.6))
	draw_rect(r, Color(d.color), false, 2)
	_glyph(a + Vector2(T, T) / 2, d.glyph, 15, Color(d.color))


func _draw_kakera(c: Vector2, col: Color, scale: float) -> void:
	var b := 0.7 + 0.3 * sin(_t * 3.0)
	for i in range(4, 0, -1):
		draw_circle(c, (5 + i * 4) * scale, Color(col, 0.08 * b))
	var s := 7.0 * scale
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s * 1.4), c + Vector2(s * 0.75, 0), c + Vector2(0, s * 1.2), c + Vector2(-s * 0.75, 0)]), Color(col.lerp(Color.WHITE, 0.5), 0.95))


func _draw_enemy(e: Game.Enemy, pos: Vector2) -> void:
	var c := pos + Vector2(T, T) / 2
	if e.disguise != "":
		if e.disguise == "kakera":
			_draw_kakera(c, Color(1, 1, 0.95), 1.0)
		else:
			_draw_item_token(pos, e.disguise)
		return
	var d := DB.enemy(e.kind)
	var col := Color(d.color)
	var r := T * (0.62 if e.kind == "mizukage" else 0.44)
	if _flash.has(e.id):
		col = Color.WHITE
	if e.kind == "mizukage":
		var wob := sin(_t * 2.0) * 2.0
		draw_circle(c, r + 6 + wob, Color(0.3, 0.55, 1.0, 0.18))
	draw_circle(c, r + 2, Color(0, 0, 0, 0.85))
	draw_circle(c, r, col.darkened(0.55))
	draw_arc(c, r, 0, TAU, 24, col, 2.5)
	_glyph(c, d.glyph, 17 if e.kind != "mizukage" else 20, col.lightened(0.3))
	if e.stun > 0:
		_glyph(c + Vector2(0, -T * 0.7), "zz", 13, Color(0.7, 0.85, 1))
	# 次の一手（BTL-03）：攻撃は赤い「！」、視線は紫の目、移動は小さな点
	var top := c + Vector2(T * 0.38, -T * 0.42)
	match e.intent:
		"attack":
			draw_circle(top, 8, Color(0, 0, 0, 0.9))
			_glyph(top, "!", 15, Color(1, 0.35, 0.3))
		"gaze":
			draw_circle(top, 9, Color(0, 0, 0, 0.9))
			draw_arc(top, 6, 0, TAU, 14, Color(0.8, 0.55, 1), 2)
			draw_circle(top, 2.5, Color(0.8, 0.55, 1))
	if e.hp < e.max_hp and e.kind != "mizukage":
		var w := T - 6.0
		draw_rect(Rect2(pos + Vector2(3, T - 4), Vector2(w, 3)), Color(0, 0, 0, 0.8))
		draw_rect(Rect2(pos + Vector2(3, T - 4), Vector2(w * e.hp / e.max_hp, 3)), Color(1, 0.4, 0.35))


func _draw_player(pos: Vector2) -> void:
	var g := game
	var c := pos + Vector2(T, T) / 2
	var a := 0.45 if g.hidden > 0 else 1.0
	var col := Color(0.95, 0.95, 1.0, a)
	if _flash.has(0):
		col = Color(1, 0.4, 0.4, a)
	draw_circle(c, T * 0.48, Color(0, 0, 0, 0.9 * a))
	draw_circle(c, T * 0.44, Color(0.25, 0.27, 0.32, a))
	draw_arc(c, T * 0.44, 0, TAU, 24, col, 2.5)
	_glyph(c, "ユ", 17, col)
	# 向き
	var f := Vector2(g.player.facing).normalized()
	var tip := c + f * T * 0.72
	var side := f.orthogonal() * 5
	draw_colored_polygon(PackedVector2Array([tip, c + f * T * 0.5 + side, c + f * T * 0.5 - side]), Color(1, 0.9, 0.5, a))
	if g.player.confused > 0:
		_glyph(c + Vector2(0, -T * 0.75), "@", 14, Color(0.85, 0.6, 1))
