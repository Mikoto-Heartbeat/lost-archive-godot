class_name Game
extends RefCounted
## ゲームのルール本体。画面には一切触らない。
## 画面側は状態を読むだけ、操作は act() に行動を渡すだけ。
## 画面に伝えたい出来事（ヒット、会話の開始、効果音など）は events に積み、画面側が取り出して演出する。

enum State { PLAY, DEAD, CLEAR }

const DIRS: Array[Vector2i] = [
	Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1),
	Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1),
]
const BOOK_EFFECTS := ["全回復", "ワープ", "爆発", "混乱"]
## チュートリアルで教える順番。1回に1つだけ、前のを教え終わってから次へ進む
const TUTORIAL_ORDER := ["walk", "nozokime", "fight", "kakera"]


class Enemy:
	var id: int
	var kind: String
	var pos: Vector2i
	var hp: int
	var max_hp: int
	var atk: int
	## 次のターンにしようとしていること: none / move / attack / gaze
	var intent := "none"
	var stun := 0
	var cooldown := 0
	var awake := false
	## アケタガリが化けている間は、化けている物の種類（アイテム名 または "kakera"）
	var disguise := ""
	var slow_tick := 0


class Player:
	var pos := Vector2i.ZERO
	var hp := 0
	var max_hp := 0
	var atk := 0
	var lvl := 1
	var exp := 0
	var facing := Vector2i(0, 1)
	var confused := 0
	var inventory: Array = []


var rng: Rng
var floor_no := 0
var level: Dungeon
var player := Player.new()
var enemies: Array[Enemy] = []
## 床に落ちている物 {pos: Vector2i, item: Dictionary}
var items: Array = []
## 置いてあるカケラ {pos, id}
var fragment_pickups: Array = []
## 記憶のカケラ（拾うと会話） {pos, id}
var memory_pickups: Array = []
## 少年の痕跡 {pos, text, seen}
var trace := {}
var floor_turn := 0
var total_turns := 0
var log: Array[String] = []
var events: Array[Dictionary] = []
var state := State.PLAY
var explored := PackedByteArray()
var visible := PackedByteArray()

# ── プレイをまたいで残るもの（倒れても消えない：SAV-02） ──
## 持っているカケラ（id → true）。合成に成功したときだけ消える
var fragments := {}
## 作った能力（id → true）
var abilities := {}
## 見た会話（id → true）
var seen_talks := {}
var deaths := 0

## フロアの色づき（0＝灰色のまま、1＝色が戻りきった）。カケラを拾うたびに少し増え、階が変わると灰色に戻る
var floor_color := 0.0

# ── チュートリアル（少年の声が、1つずつ教える） ──
## true のときだけ動く。テストやボットは false のまま（いつものゲームと同じ）
var tutorial := false
## 教え終わったこと（id → true）。倒れても残るので、同じことは二度教えない
var tut_done := {}

var hidden := 0
var hide_used := false
var _wait_streak := 0
var _room_watch := {}
var _next_id := 1
var _dist := PackedInt32Array()


func _init(seed_value: int, skip_floor := false, with_tutorial := false) -> void:
	tutorial = with_tutorial
	DB.ensure()
	rng = Rng.new(seed_value)
	explored.resize(Dungeon.W * Dungeon.H)
	visible.resize(Dungeon.W * Dungeon.H)
	_dist.resize(Dungeon.W * Dungeon.H)
	_reset_player()
	if not skip_floor:
		enter_floor(0)


func _reset_player() -> void:
	var p := Player.new()
	p.hp = DB.bal.player.hp
	p.max_hp = p.hp
	p.atk = DB.bal.player.atk
	for k in DB.bal.player.start_items:
		p.inventory.append(_make_item(k))
	player = p


## 倒れたあと、1階からやり直す。アーカイブ（カケラ・能力・見た会話）は残し、レベルと持ち物は最初に戻す
func restart_run() -> void:
	_reset_player()
	state = State.PLAY
	log.clear()
	enter_floor(0)


# ───────── フロア ─────────

func enter_floor(n: int) -> void:
	floor_no = n
	floor_turn = 0
	floor_color = 0.0
	level = Dungeon.generate(rng)
	enemies.clear()
	items.clear()
	fragment_pickups.clear()
	memory_pickups.clear()
	trace = {}
	hidden = 0
	hide_used = false
	_wait_streak = 0
	_room_watch = {}
	explored.fill(0)
	var def: Dictionary = DB.floors()[n]
	var start_idx := rng.rint(0, level.rooms.size() - 1)
	var sr: Rect2i = level.rooms[start_idx]
	var start = _random_free_in(sr)
	player.pos = start if start != null else sr.position

	var others: Array = []
	for i in level.rooms.size():
		if i != start_idx:
			others.append(level.rooms[i])
	for kind in def.enemies.keys():
		for i in int(def.enemies[kind]):
			var p = _random_free_in(rng.pick(others))
			if p != null:
				spawn_enemy(kind, p)
	for i in int(def.items):
		var p = _random_free_in(rng.pick(level.rooms))
		if p != null:
			items.append({"pos": p, "item": random_item()})
	_place_fragments()
	_place_story(def, start_idx, others)
	_place_tutorial(start_idx)
	say(def.intro)
	if abilities.has("umbrella"):
		say("約束の傘が、雨を少し遠ざけている。")
	events.append({"type": "floor", "floor": n})
	update_visibility()
	plan_intents()
	_check_tutorial()


func _place_story(def: Dictionary, start_idx: int, others: Array) -> void:
	# 少年の痕跡（EXP-10）：部屋の隅に置く。人の姿は出さない
	if def.has("trace"):
		var r: Rect2i = rng.pick(others)
		var corners := [r.position, Vector2i(r.end.x - 1, r.position.y), Vector2i(r.position.x, r.end.y - 1), r.end - Vector2i.ONE]
		for c in rng.shuffle(corners):
			if _is_open_spot(c):
				trace = {"pos": c, "text": def.trace, "seen": false}
				break
	# 記憶のカケラ（FRG-04）：まだ見ていない場面だけ置く。始まりの部屋から遠い部屋に
	if def.has("memory") and not seen_talks.has(def.memory):
		var room: Rect2i = rng.pick(others)
		var p = _random_free_in(room)
		if p != null:
			memory_pickups.append({"pos": p, "id": def.memory})
	# 軽い発見（アケタガリ）：初めて化けた敵がいる階で、始まりの部屋に「カケラのふりをした」アケタガリを置く
	if not seen_talks.has("discovery") and def.enemies.has("aketagari"):
		var sr: Rect2i = level.rooms[start_idx]
		for t in 30:
			var p = _random_free_in(sr)
			if p != null and _cheb(p, player.pos) >= 2:
				var e := spawn_enemy("aketagari", p)
				e.disguise = "kakera"
				break


## チュートリアル中の1階には、教え役のノゾキメを1体だけ「始まりの部屋にいちばん近い部屋」に置く
func _place_tutorial(start_idx: int) -> void:
	if not tutorial or floor_no != 0 or tut_done.has("nozokime"):
		return
	var sr: Rect2i = level.rooms[start_idx]
	var best := -1
	var bd := INF
	for i in level.rooms.size():
		if i == start_idx:
			continue
		var d := (Vector2(level.rooms[i].get_center()) - Vector2(sr.get_center())).length()
		if d < bd:
			bd = d
			best = i
	if best < 0:
		return
	for k in int(DB.bal.tutorial.get("nozokime_1f", 1)):
		var p = _random_free_in(level.rooms[best])
		if p != null:
			spawn_enemy("nozokime", p)


func _is_open_spot(c: Vector2i) -> bool:
	return is_free(c.x, c.y) and c != level.stairs and item_at(c) == null and fragment_at(c) == null


## このフロアで雨の強敵が来るターン（能力で延びる）
func rain_limit() -> int:
	var limit: int = int(DB.floors()[floor_no].rain_limit)
	if tutorial_floor():
		limit = int(DB.bal.tutorial.rain_limit_1f)  # 雨を体験できるよう、チュートリアルの1階だけ早めに来る
	if abilities.has("umbrella"):
		limit *= 2
	if abilities.has("shelter"):
		limit += int(DB.bal.shelter_bonus)
	return limit


## "light" 小雨 / "heavy" 強い雨 / "storm" 強敵が来た
func rain_level() -> String:
	var limit := rain_limit()
	if floor_turn >= limit:
		return "storm"
	if floor_turn >= limit - int(DB.bal.rain_warning):
		return "heavy"
	return "light"


# ───────── カケラとアーカイブ ─────────

func _place_fragments() -> void:
	var st := level.stairs
	# 閉じた扉：階段からいちばん遠い部屋
	var far: Rect2i = level.rooms[0]
	var far_d := -1.0
	for r in level.rooms:
		var d: float = absf(r.position.x + r.size.x / 2.0 - st.x) + absf(r.position.y + r.size.y / 2.0 - st.y)
		if d > far_d:
			far_d = d
			far = r
	var dp = _random_free_in(far)
	if dp != null:
		fragment_pickups.append({"pos": dp, "id": "door"})
	# 灯りのない窓：行き止まりの通路（部屋の外で、上下左右の床が1つだけのマス）
	var ends: Array = []
	for y in Dungeon.H:
		for x in Dungeon.W:
			if not level.is_floor(x, y) or level.room_at(x, y) >= 0:
				continue
			var n := 0
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				if level.is_floor(x + d.x, y + d.y):
					n += 1
			if n == 1:
				ends.append(Vector2i(x, y))
	var wp = rng.pick(ends) if ends.size() > 0 else _random_free_in(rng.pick(level.rooms))
	if wp != null and fragment_at(wp) == null:
		fragment_pickups.append({"pos": wp, "id": "window"})


func fragment_at(p: Vector2i):
	for f in fragment_pickups:
		if f.pos == p:
			return f
	return null


func memory_at(p: Vector2i):
	for f in memory_pickups:
		if f.pos == p:
			return f
	return null


func grant_fragment(id: String) -> void:
	var name: String = DB.fragment(id).name
	if fragments.has(id):
		say("カケラ「%s」の気配がした。（もう持っている）" % name)
		return
	fragments[id] = true
	floor_color = minf(1.0, floor_color + float(DB.bal.get("floor_color_per_fragment", 0.34)))
	say("カケラ「%s」を手に入れた。アーカイブに記録された。" % name)
	events.append({"type": "fragment", "id": id})


## アーカイブでカケラ3つを組み合わせる。ターンは進まない
func craft(ids: Array) -> Dictionary:
	if ids.size() != 3:
		return {"ok": false, "msg": "カケラを3つ選んでください。"}
	for i in ids:
		if not fragments.has(i):
			return {"ok": false, "msg": "持っていないカケラが混ざっている。"}
	var a := DB.find_recipe(ids)
	if a.is_empty():
		return {"ok": false, "msg": "この組み合わせでは、何も生まれなかった。（カケラは失われない）"}
	if abilities.has(a.id):
		return {"ok": false, "msg": "「%s」はもう持っている。" % a.name}
	for i in ids:
		fragments.erase(i)
	abilities[a.id] = true
	var msg := "能力「%s」が生まれた！ %s" % [a.name, a.effect]
	if a.id == "umbrella":
		var before := enemies.size()
		enemies = enemies.filter(func(e): return e.kind != "mizukage")
		if enemies.size() < before:
			msg += " 雨の強敵が消えていった。"
	say(msg)
	events.append({"type": "ability", "id": a.id})
	plan_intents()
	return {"ok": true, "msg": msg, "ability": a.id}


func spawn_enemy(kind: String, p: Vector2i) -> Enemy:
	var d := DB.enemy(kind)
	var e := Enemy.new()
	e.id = _next_id
	_next_id += 1
	e.kind = kind
	e.pos = p
	e.hp = int(d.hp)
	e.max_hp = e.hp
	e.atk = int(d.atk)
	e.awake = kind == "mizukage"
	if kind == "aketagari":
		e.disguise = rng.pick(DB.bal.item_table)
	enemies.append(e)
	return e


func _make_item(kind: String) -> Dictionary:
	var it := {"kind": kind, "charges": 1}
	if kind == "wand":
		it.charges = int(DB.item("wand").charges)
	if kind == "book":
		it.effect = rng.rint(0, 3)
	return it


func random_item() -> Dictionary:
	return _make_item(rng.pick(DB.bal.item_table))


func _random_free_in(r: Rect2i):
	for t in 30:
		var p := Vector2i(rng.rint(r.position.x, r.end.x - 1), rng.rint(r.position.y, r.end.y - 1))
		if is_free(p.x, p.y) and p != level.stairs and item_at(p) == null and fragment_at(p) == null and memory_at(p) == null:
			return p
	return null


# ───────── 地形と判定 ─────────

static func _cheb(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


func is_floor(x: int, y: int) -> bool:
	return level.is_floor(x, y)


func enemy_at(p: Vector2i) -> Enemy:
	for e in enemies:
		if e.pos == p:
			return e
	return null


func item_at(p: Vector2i):
	for i in items:
		if i.pos == p:
			return i
	return null


func is_free(x: int, y: int) -> bool:
	return is_floor(x, y) and enemy_at(Vector2i(x, y)) == null and player.pos != Vector2i(x, y)


## 斜め移動は、両側の角が床のときだけ通れる（壁の角はすり抜けられない）
func can_step(x: int, y: int, dx: int, dy: int) -> bool:
	if not is_floor(x + dx, y + dy):
		return false
	if dx != 0 and dy != 0:
		return is_floor(x + dx, y) and is_floor(x, y + dy)
	return true


func can_melee(a: Vector2i, b: Vector2i) -> bool:
	if _cheb(a, b) != 1:
		return false
	return can_step(a.x, a.y, b.x - a.x, b.y - a.y)


## 2点の間に壁がなければ true（ノゾキメの視線判定）
func has_los(a: Vector2i, b: Vector2i) -> bool:
	var x0 := a.x
	var y0 := a.y
	var dx := absi(b.x - x0)
	var dy := -absi(b.y - y0)
	var sx := 1 if x0 < b.x else -1
	var sy := 1 if y0 < b.y else -1
	var err := dx + dy
	while true:
		if x0 == b.x and y0 == b.y:
			return true
		if not (x0 == a.x and y0 == a.y) and not is_floor(x0, y0):
			return false
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy
	return true


## 敵からプレイヤーが見えるか（同じ部屋にいる、または近くで視線が通る）
func can_see(e: Vector2i) -> bool:
	var r := level.room_at(player.pos.x, player.pos.y)
	if r >= 0 and r == level.room_at(e.x, e.y):
		return true
	return _cheb(e, player.pos) <= int(DB.bal.awareness.corridor_dist) and has_los(e, player.pos)


# ───────── プレイヤーの行動 ─────────
## a = {"type": "move"/"turn"/"wait"/"use"/"throw"/"descend"/"hide", "dir": Vector2i, "index": int}
## 行動してターンが進んだら true

func act(a: Dictionary) -> bool:
	if state != State.PLAY:
		return false
	var used := false
	match a.type:
		"turn":
			player.facing = a.dir
			return false
		"wait":
			if player.hp < player.max_hp and total_turns % int(DB.bal.player.wait_heal_every) == 0:
				player.hp += 1
			_wait_streak += 1
			used = true
		"hide":
			if not abilities.has("hide"):
				return false
			if hide_used:
				say("かくれんぼは、このフロアではもう使った。")
				return false
			hide_used = true
			hidden = int(DB.bal.hide_turns)
			say("息をひそめた。%dターンの間、敵から見えない。" % hidden)
			events.append({"type": "sfx", "name": "skill_use"})
			used = true
		"move":
			used = _player_move(a.dir)
		"use":
			used = _use_item(a.index)
		"throw":
			used = _throw_item(a.index)
		"descend":
			used = _descend()
			if used:
				return true
	if a.type != "wait":
		_wait_streak = 0
	if used:
		_end_turn()
	return used


func _player_move(dir: Vector2i) -> bool:
	var p := player
	if p.confused > 0:
		dir = rng.pick(DIRS)
	p.facing = dir
	var t := p.pos + dir
	var target := enemy_at(t)
	if target != null:
		if not can_step(p.pos.x, p.pos.y, dir.x, dir.y):
			say("壁の角が邪魔で攻撃できない。")
			return p.confused > 0
		if target.disguise != "":
			reveal_mimic(target, true)
			return true
		_player_attack(target)
		return true
	if not can_step(p.pos.x, p.pos.y, dir.x, dir.y):
		return p.confused > 0  # 混乱中に壁へ当たってもターンは進む
	p.pos = t
	events.append({"type": "step"})
	_pick_up()
	var fr = fragment_at(p.pos)
	if fr != null:
		fragment_pickups.erase(fr)
		grant_fragment(fr.id)
	var mem = memory_at(p.pos)
	if mem != null:
		memory_pickups.erase(mem)
		seen_talks[mem.id] = true
		say("記憶のカケラが、強く光った。")
		events.append({"type": "talk", "id": mem.id})
	if p.pos == level.stairs:
		say("上へ続く階段がある。（Enterで登る）")
	return true


func _pick_up() -> void:
	var fi = item_at(player.pos)
	if fi == null:
		return
	var name: String = DB.item(fi.item.kind).name
	if player.inventory.size() >= int(DB.bal.player.inventory_max):
		say("%sがある。持ち物がいっぱいだ。" % name)
		return
	player.inventory.append(fi.item)
	items.erase(fi)
	say("%sを拾った。" % name)
	events.append({"type": "sfx", "name": "map_menu"})


func _player_attack(e: Enemy) -> void:
	var dmg: int = player.atk + rng.rint(0, int(DB.bal.attack_random_max))
	events.append({"type": "attack", "from": player.pos, "to": e.pos})
	damage_enemy(e, dmg)


func damage_enemy(e: Enemy, dmg: int) -> void:
	var d := DB.enemy(e.kind)
	e.awake = true
	if d.get("invincible", false):
		say("%sには、何も効かない。……逃げるしかない。" % d.name)
		events.append({"type": "hit", "pos": e.pos, "dmg": 0, "who": "enemy", "id": e.id})
		return
	e.hp -= dmg
	say("%sに%dのダメージ。" % [d.name, dmg])
	events.append({"type": "hit", "pos": e.pos, "dmg": dmg, "who": "enemy", "id": e.id})
	if e.hp <= 0:
		enemies.erase(e)
		say("%sをたおした。" % d.name)
		events.append({"type": "kill", "pos": e.pos, "id": e.id})
		_gain_exp(int(d.exp))


func _gain_exp(n: int) -> void:
	var p := player
	p.exp += n
	var table: Array = DB.bal.level_exp
	while p.lvl < table.size() and p.exp >= int(table[p.lvl]):
		p.lvl += 1
		p.max_hp += int(DB.bal.level_up.max_hp)
		p.hp = mini(p.max_hp, p.hp + int(DB.bal.level_up.max_hp))
		p.atk += int(DB.bal.level_up.atk)
		say("レベルが%dに上がった！" % p.lvl)
		events.append({"type": "levelup"})


func reveal_mimic(e: Enemy, bite: bool) -> void:
	e.disguise = ""
	e.awake = true
	if bite:
		say("アイテムだと思ったら、アケタガリだった！")
		damage_player(e.atk, "アケタガリ", e.pos)
	else:
		say("正体を暴いた！ アケタガリだ。")
		grant_fragment("lens")


func damage_player(dmg: int, by: String, from := Vector2i(-1, -1)) -> void:
	player.hp -= dmg
	# 安全網：チュートリアルの1階では倒れない（HPは1で踏みとどまる）
	if player.hp <= 0 and tutorial_floor() and deaths == 0:
		player.hp = 1
		say("%sの攻撃。……ぎりぎりで、踏みとどまった。" % by)
		events.append({"type": "hit", "pos": player.pos, "dmg": dmg, "who": "player", "from": from})
		return
	say("%sの攻撃。%dのダメージを受けた。" % [by, dmg])
	events.append({"type": "hit", "pos": player.pos, "dmg": dmg, "who": "player", "from": from})
	if player.hp <= 0:
		player.hp = 0
		state = State.DEAD
		deaths += 1
		say("目の前が暗くなった……。")
		events.append({"type": "dead"})


# ───────── アイテム ─────────

func _use_item(i: int) -> bool:
	var p := player
	if i < 0 or i >= p.inventory.size():
		return false
	var it: Dictionary = p.inventory[i]
	match it.kind:
		"herb":
			if p.hp >= p.max_hp:
				p.max_hp += 2
				p.hp = p.max_hp
				say("薬草を食べた。最大HPが2増えた。")
			else:
				p.hp = mini(p.max_hp, p.hp + int(DB.item("herb").heal))
				say("薬草を食べた。HPが回復した。")
			p.inventory.remove_at(i)
			events.append({"type": "heal"})
			return true
		"stone":
			say("投げ石は投げて使おう。（Tで投げる）")
			return false
		"wand":
			_zap_knockback()
			it.charges -= 1
			if it.charges <= 0:
				p.inventory.remove_at(i)
				say("杖は砕けて消えた。")
			return true
		"scroll":
			var n := 0
			for e in enemies:
				if visible[Dungeon.idx(e.pos.x, e.pos.y)] == 1:
					e.stun = int(DB.item("scroll").stun)
					n += 1
			say("目くらまし！ %d体の敵が動けなくなった。" % n if n > 0 else "巻物は光ったが、誰もいなかった。")
			events.append({"type": "flash"})
			p.inventory.remove_at(i)
			return true
		"book":
			p.inventory.remove_at(i)
			_read_book(int(it.get("effect", rng.rint(0, 3))))
			return true
	return false


func _read_book(effect: int) -> void:
	var p := player
	match effect:
		0:
			p.hp = p.max_hp
			say("本には優しい物語が書いてあった。HPが全回復した。")
			events.append({"type": "heal"})
		1:
			var pos = _random_free_in(rng.pick(level.rooms))
			if pos != null:
				p.pos = pos
			say("ページをめくると、別の場所にいた。")
			events.append({"type": "warp"})
		2:
			say("本が弾けた！")
			events.append({"type": "explode", "pos": p.pos})
			for e in enemies.duplicate():
				if _cheb(e.pos, p.pos) <= 1:
					damage_enemy(e, 6)
			damage_player(3, "本")
		_:
			p.confused = int(DB.bal.confusion_turns)
			say("文字がぐるぐる回る……混乱した。")


## 向いている方向へ一直線に飛ぶ。最初に当たった敵と、止まったマスを返す
func _trace_line(max_dist: int) -> Dictionary:
	var p := player
	var d := p.facing
	var last := p.pos
	for i in range(1, max_dist + 1):
		var c := p.pos + d * i
		if not can_step(last.x, last.y, d.x, d.y):
			break
		var e := enemy_at(c)
		if e != null:
			return {"hit": e, "last": last}
		last = c
	return {"hit": null, "last": last}


func _throw_item(i: int) -> bool:
	var p := player
	if i < 0 or i >= p.inventory.size():
		return false
	var it: Dictionary = p.inventory[i]
	p.inventory.remove_at(i)
	var name: String = DB.item(it.kind).name
	var r := _trace_line(int(DB.bal.throw_range))
	var hit: Enemy = r.hit
	events.append({"type": "throw", "from": p.pos, "to": hit.pos if hit != null else r.last, "kind": it.kind})
	if hit != null:
		if hit.disguise != "":
			say("%sが当たった。" % name)
			reveal_mimic(hit, false)
		var dmg: int = int(DB.item("stone").damage) if it.kind == "stone" else 1
		say("%sが%sに当たった。" % [name, DB.enemy(hit.kind).name])
		damage_enemy(hit, dmg)
	else:
		if r.last != p.pos and item_at(r.last) == null:
			items.append({"pos": r.last, "item": it})
		say("%sを投げた。何にも当たらなかった。" % name)
	return true


func _zap_knockback() -> void:
	var r := _trace_line(10)
	var hit: Enemy = r.hit
	if hit == null:
		say("杖を振ったが、何も起きなかった。")
		return
	if hit.disguise != "":
		reveal_mimic(hit, false)
	var d := player.facing
	var push: int = int(DB.item("wand").push)
	var moved := 0
	while moved < push and can_step(hit.pos.x, hit.pos.y, d.x, d.y) and is_free(hit.pos.x + d.x, hit.pos.y + d.y):
		hit.pos += d
		moved += 1
	say("%sを吹き飛ばした！" % DB.enemy(hit.kind).name)
	events.append({"type": "knockback", "id": hit.id})
	if moved < push:
		say("壁にぶつかった。")
		damage_enemy(hit, int(DB.item("wand").wall_damage))


func _descend() -> bool:
	if player.pos != level.stairs:
		say("ここに階段はない。")
		return false
	for e in enemies:
		if e.kind == "mizukage":
			grant_fragment("rainsound")
			break
	events.append({"type": "sfx", "name": "stairs"})
	if floor_no + 1 >= DB.floors().size():
		state = State.CLEAR
		say("灰色の階を、抜けた。")
		events.append({"type": "clear"})
		return true
	enter_floor(floor_no + 1)
	return true


# ───────── ターン終了と敵の行動 ─────────

func _end_turn() -> void:
	total_turns += 1
	floor_turn += 1
	if player.confused > 0:
		player.confused -= 1
	_compute_dist()
	for e in enemies.duplicate():
		if state != State.PLAY:
			break
		if not enemies.has(e):
			continue
		# 止まっている敵はこのターン丸ごと動けない
		if e.stun > 0:
			e.stun -= 1
			continue
		for s in int(DB.enemy(e.kind).speed):
			if state != State.PLAY:
				break
			_enemy_act(e)
	if hidden > 0:
		hidden -= 1
	_tick_rain()
	_check_fragment_conditions()
	_check_story()
	update_visibility()
	plan_intents()
	_check_tutorial()


# ───────── チュートリアル ─────────

## チュートリアルの1階にいる間は true（雨が早めに来る・倒れない）
func tutorial_floor() -> bool:
	return tutorial and floor_no == 0


## 次に教えることの条件がそろったら、出来事 {"type": "tutorial", "id": …} を出す。1ターンに1つだけ
func _check_tutorial() -> void:
	if not tutorial or state != State.PLAY:
		return
	for id in TUTORIAL_ORDER:
		if tut_done.has(id):
			continue
		if _tutorial_ready(id):
			_fire_tutorial(id)
			return
		break  # 順番を守る：前のを教えるまで、次は教えない
	# 雨だけは順番の外。来たらすぐ教える（逃げるしかないので）
	if not tut_done.has("rain") and _tutorial_ready("rain"):
		_fire_tutorial("rain")


func _tutorial_ready(id: String) -> bool:
	match id:
		"walk":
			return true
		"nozokime":
			for e in enemies:
				if e.kind == "nozokime" and e.disguise == "" and is_visible(e.pos):
					return true
		"fight":
			for e in enemies:
				if e.kind != "mizukage" and e.disguise == "" and is_visible(e.pos) and _cheb(e.pos, player.pos) <= 2:
					return true
		"kakera":
			return not fragments.is_empty() or not abilities.is_empty()
		"rain":
			return enemies.any(func(e): return e.kind == "mizukage")
	return false


func _fire_tutorial(id: String) -> void:
	tut_done[id] = true
	events.append({"type": "tutorial", "id": id})


## 画面の部品を出してよいか。チュートリアルでなければ全部出す
## enemy=左の敵の欄 / log=ログ / status=レベル・攻撃・経験 / yume=ユメの顔 / archive=アーカイブと能力 / clock=雨の時計
func ui_unlocked(part: String) -> bool:
	if not tutorial:
		return true
	match part:
		"enemy":
			return tut_done.has("nozokime") or tut_done.has("fight")
		"log", "status", "yume":
			return tut_done.has("fight")
		"archive":
			return tut_done.has("kakera") or not abilities.is_empty()
		"clock":
			return tut_done.has("rain") or rain_level() != "light"
	return true


func _check_story() -> void:
	# 少年の痕跡：近くを通ったら一文
	if not trace.is_empty() and not trace.seen and _cheb(trace.pos, player.pos) <= 1:
		trace.seen = true
		say(trace.text)
		events.append({"type": "trace", "pos": trace.pos})
	# 軽い発見：カケラに化けたアケタガリの隣に来たら会話
	if not seen_talks.has("discovery"):
		for e in enemies:
			if e.disguise == "kakera" and _cheb(e.pos, player.pos) <= 1:
				seen_talks["discovery"] = true
				enemies.erase(e)  # 会話の最後で、偽物は壁の隅へ消える
				events.append({"type": "talk", "id": "discovery"})
				break


## 条件を満たしたときにだけ出るカケラの判定
func _check_fragment_conditions() -> void:
	# 濡れた手紙：強い雨の中で5ターン続けて足踏み
	if rain_level() != "light" and _wait_streak >= 5:
		_wait_streak = 0
		grant_fragment("letter")
	# 小さな足音：敵がいる部屋に入り、誰にも気づかれずに出る
	var r := level.room_at(player.pos.x, player.pos.y)
	if r >= 0 and (_room_watch.is_empty() or _room_watch.room != r):
		var ids := []
		for e in enemies:
			if e.kind != "mizukage" and e.disguise == "" and level.room_at(e.pos.x, e.pos.y) == r:
				ids.append(e.id)
		_room_watch = {"room": r, "ids": ids}
	elif r < 0 and not _room_watch.is_empty():
		var w := _room_watch
		_room_watch = {}
		if w.ids.size() > 0:
			var unseen := true
			for id in w.ids:
				var found: Enemy = null
				for e in enemies:
					if e.id == id:
						found = e
				if found == null or found.awake:
					unseen = false
			if unseen:
				grant_fragment("steps")


func _tick_rain() -> void:
	var limit := rain_limit()
	if floor_turn == limit - int(DB.bal.rain_warning):
		say("雨が強くなってきた……。急いだほうがいい。")
		events.append({"type": "rain", "level": "heavy"})
	if floor_turn == limit:
		var pos = _farthest_free_tile()
		if pos != null:
			spawn_enemy("mizukage", pos)
			say("雨の中から、何かがこちらへ来る……！")
			events.append({"type": "rain", "level": "storm"})


func _farthest_free_tile():
	_compute_dist()
	var best = null
	var best_d := -1
	for y in Dungeon.H:
		for x in Dungeon.W:
			var d := _dist[Dungeon.idx(x, y)]
			if d > best_d and is_free(x, y):
				best_d = d
				best = Vector2i(x, y)
	return best


## プレイヤーからの歩数マップ（敵の追跡に使う）
func _compute_dist() -> void:
	_dist.fill(-1)
	var start := Dungeon.idx(player.pos.x, player.pos.y)
	var q: Array[int] = [start]
	_dist[start] = 0
	var h := 0
	while h < q.size():
		var cur := q[h]
		h += 1
		var cx := cur % Dungeon.W
		var cy := cur / Dungeon.W
		for d in DIRS:
			if not can_step(cx, cy, d.x, d.y):
				continue
			var ni := Dungeon.idx(cx + d.x, cy + d.y)
			if _dist[ni] != -1:
				continue
			_dist[ni] = _dist[cur] + 1
			q.append(ni)


func _step_toward(e: Enemy, away := false) -> bool:
	var best_d := _dist[Dungeon.idx(e.pos.x, e.pos.y)]
	var best := Vector2i.ZERO
	var found := false
	for d in rng.shuffle(DIRS.duplicate()):
		if not can_step(e.pos.x, e.pos.y, d.x, d.y) or not is_free(e.pos.x + d.x, e.pos.y + d.y):
			continue
		var nd := _dist[Dungeon.idx(e.pos.x + d.x, e.pos.y + d.y)]
		if nd < 0:
			continue
		if (nd > best_d) if away else (nd < best_d):
			best_d = nd
			best = d
			found = true
	if not found:
		return false
	e.pos += best
	return true


func _wander(e: Enemy) -> void:
	var d: Vector2i = rng.pick(DIRS)
	if can_step(e.pos.x, e.pos.y, d.x, d.y) and is_free(e.pos.x + d.x, e.pos.y + d.y):
		e.pos += d


func _enemy_attack(e: Enemy) -> void:
	events.append({"type": "attack", "from": e.pos, "to": player.pos, "enemy": true})
	damage_player(e.atk, DB.enemy(e.kind).name, e.pos)


func _enemy_act(e: Enemy) -> void:
	var p := player
	if e.cooldown > 0:
		e.cooldown -= 1
	if e.disguise != "":
		return  # 化けている間はじっとしている
	if hidden > 0:
		_wander(e)  # かくれんぼ中は誰にも見つからない
		return
	var aw: Dictionary = DB.bal.awareness
	if not e.awake and can_see(e.pos) and (_cheb(e.pos, p.pos) <= int(aw.sure_dist) or rng.chance(float(aw.chance))):
		e.awake = true
		events.append({"type": "notice", "id": e.id})
	var def := DB.enemy(e.kind)
	match e.kind:
		"nozokime":
			# 予告していた視線は、まだ視線が通っていれば当たる。角に隠れればかわせる
			if e.intent == "gaze" and _cheb(e.pos, p.pos) <= int(def.gaze_max) and has_los(e.pos, p.pos):
				p.confused = int(DB.bal.confusion_turns)
				e.cooldown = int(def.gaze_cooldown)
				e.intent = "none"
				say("%sと目が合った！ 混乱した。" % def.name)
				events.append({"type": "gaze", "from": e.pos})
				return
			if not e.awake:
				_wander(e)
				return
			var d := _cheb(e.pos, p.pos)
			if d <= 1:
				if not _step_toward(e, true) and can_melee(e.pos, p.pos):
					_enemy_attack(e)
			elif d > 3:
				_step_toward(e)
		"aketagari":
			# 正体を現したあとは動きが遅い（2ターンに1回）
			e.slow_tick ^= 1
			if e.slow_tick == 0:
				return
			if can_melee(e.pos, p.pos):
				_enemy_attack(e)
				return
			_step_toward(e)
		_:
			if can_melee(e.pos, p.pos):
				_enemy_attack(e)
				return
			if e.awake:
				_step_toward(e)
			else:
				_wander(e)


## 各敵の「次の一手」を決めて表示用に保存する（BTL-03）
func plan_intents() -> void:
	var p := player
	for e in enemies:
		if e.disguise != "" or e.stun > 0 or hidden > 0:
			e.intent = "none"
			continue
		var def := DB.enemy(e.kind)
		var d := _cheb(e.pos, p.pos)
		if e.kind == "nozokime" and e.cooldown == 0 and e.awake and d >= int(def.gaze_min) and d <= int(def.gaze_max) and has_los(e.pos, p.pos):
			e.intent = "gaze"
		elif can_melee(e.pos, p.pos):
			e.intent = "attack"
		else:
			e.intent = "move" if e.awake else "none"


# ───────── 視界（EXP-06） ─────────

func update_visibility() -> void:
	visible.fill(0)
	var p := player.pos
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			_mark(p.x + dx, p.y + dy)
	var r := level.room_at(p.x, p.y)
	if r >= 0:
		var room: Rect2i = level.rooms[r]
		for y in range(room.position.y - 1, room.end.y + 1):
			for x in range(room.position.x - 1, room.end.x + 1):
				_mark(x, y)


func _mark(x: int, y: int) -> void:
	if not Dungeon.in_bounds(x, y):
		return
	visible[Dungeon.idx(x, y)] = 1
	explored[Dungeon.idx(x, y)] = 1


func is_visible(p: Vector2i) -> bool:
	return Dungeon.in_bounds(p.x, p.y) and visible[Dungeon.idx(p.x, p.y)] == 1


func say(msg: String) -> void:
	log.append(msg)
	if log.size() > 50:
		log.pop_front()


func take_events() -> Array[Dictionary]:
	var out := events
	events = []
	return out


# ───────── テスト用：文字の地図から盤面を作る ─────────
# '#'壁 '.'床 '@'プレイヤー '>'階段 'T'ツツキ 'N'ノゾキメ 'A'アケタガリ(化けている) 'M'ミズカゲ
static func from_ascii(lines: Array, seed_value := 1) -> Game:
	var g := Game.new(seed_value, true)
	var lv := Dungeon.empty()
	for y in lines.size():
		var line: String = lines[y]
		for x in line.length():
			var ch := line[x]
			if ch != "#":
				lv.tiles[Dungeon.idx(x, y)] = Dungeon.FLOOR
			if ch == "@":
				g.player.pos = Vector2i(x, y)
			if ch == ">":
				lv.stairs = Vector2i(x, y)
	g.level = lv
	var kinds := {"T": "tsutsuki", "N": "nozokime", "A": "aketagari", "M": "mizukage"}
	for y in lines.size():
		var line: String = lines[y]
		for x in line.length():
			if kinds.has(line[x]):
				var e := g.spawn_enemy(kinds[line[x]], Vector2i(x, y))
				e.awake = true
	g.update_visibility()
	g.plan_intents()
	return g
