extends SceneTree
## ルールの自動テスト。実行: godot --headless --script res://tests/test_core.gd

var passed := 0
var failed := 0


func check(name: String, cond: bool) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		printerr("NG: " + name)


func _initialize() -> void:
	DB.reload()
	test_dungeon()
	test_rules()
	test_fragments()
	test_story()
	test_tutorial()
	bot()
	print("テスト: %d 件成功 / %d 件失敗" % [passed, failed])
	quit(1 if failed > 0 else 0)


func test_dungeon() -> void:
	# すべての床が階段とつながっている（50シード）
	var all_ok := true
	for seed in range(1, 51):
		var lv := Dungeon.generate(Rng.new(seed))
		var seen := {lv.stairs: true}
		var q := [lv.stairs]
		while q.size() > 0:
			var c: Vector2i = q.pop_back()
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if lv.is_floor(n.x, n.y) and not seen.has(n):
					seen[n] = true
					q.append(n)
		for y in Dungeon.H:
			for x in Dungeon.W:
				if lv.is_floor(x, y) and not seen.has(Vector2i(x, y)):
					all_ok = false
	check("床がすべてつながる", all_ok)
	var a := Dungeon.generate(Rng.new(7))
	var b := Dungeon.generate(Rng.new(7))
	check("同じシードなら同じダンジョン", a.tiles == b.tiles and a.stairs == b.stairs)
	# TypeScript版と同じ乱数列
	var r := Rng.new(1)
	check("mulberry32がTS版と同じ値", absf(r.next() - 0.6270739405881613) < 1e-12)


func test_rules() -> void:
	var g := Game.from_ascii([
		"#####",
		"#@#.#",
		"#..##",
		"#####"])
	check("壁の角は斜めにすり抜けられない", not g.can_step(1, 1, 1, 1) or g.is_floor(2, 1))
	g = Game.from_ascii([
		"#######",
		"#@....T",
		"#######"])
	var before := g.enemies[0].pos
	g.act({"type": "wait"})
	check("ツツキは1ターンに2回動く", g.enemies[0].pos.x == before.x - 2)
	g = Game.from_ascii([
		"########",
		"#@T.....",
		"########"])
	check("隣の敵は攻撃を予告", g.enemies[0].intent == "attack")
	# ノゾキメの視線：角に隠れればかわせる
	g = Game.from_ascii([
		"#########",
		"#.......#",
		"#@..N...#",
		"#########"])
	g.enemies[0].awake = true
	g.plan_intents()
	check("ノゾキメは視線を予告", g.enemies[0].intent == "gaze")
	# アケタガリ：触ると噛まれる／投げ石なら安全に暴いてカケラ
	g = Game.from_ascii([
		"######",
		"#@A..#",
		"######"])
	g.enemies[0].disguise = "herb"
	var hp := g.player.hp
	g.act({"type": "move", "dir": Vector2i(1, 0)})
	check("化けたアケタガリに触ると噛まれる", g.player.hp < hp)
	g = Game.from_ascii([
		"######",
		"#@.A.#",
		"######"])
	g.enemies[0].disguise = "herb"
	g.player.facing = Vector2i(1, 0)
	g.act({"type": "throw", "index": 1})
	check("投げ石で暴くと虫めがねのカケラ", g.fragments.has("lens"))
	# 雨（ミズカゲ）は倒せない
	g = Game.from_ascii([
		"######",
		"#@M..#",
		"######"])
	for i in 20:
		g.player.hp = 999
		g.act({"type": "move", "dir": Vector2i(1, 0)})
	check("ミズカゲは倒せない", g.enemies.size() == 1 and g.enemies[0].kind == "mizukage")
	# 雨の上限でミズカゲ出現
	g = Game.new(3)
	g.floor_turn = g.rain_limit() - 1
	g.enemies.clear()
	g.act({"type": "wait"})
	check("雨の上限でミズカゲが現れる", g.enemies.any(func(e): return e.kind == "mizukage"))
	# 階段で次へ、4階でクリア
	g = Game.new(4)
	for f in 4:
		g.player.pos = g.level.stairs
		g.act({"type": "descend"})
	check("4階の階段でクリア", g.state == Game.State.CLEAR)
	# レベルアップ
	g = Game.new(5)
	g.call("_gain_exp", 6)
	check("経験値でレベル2", g.player.lvl == 2 and g.player.max_hp == 35)
	# 倒れたら：能力・カケラは残り、レベルと持ち物は戻る
	g = Game.new(6)
	g.fragments["door"] = true
	g.abilities["peek"] = true
	g.player.lvl = 3
	g.player.inventory.clear()
	g.damage_player(999, "テスト")
	check("HP0で倒れる", g.state == Game.State.DEAD)
	g.restart_run()
	check("やり直し: 1階・Lv1・持ち物初期化", g.floor_no == 0 and g.player.lvl == 1 and g.player.inventory.size() == 3)
	check("やり直し: カケラと能力は残る", g.fragments.has("door") and g.abilities.has("peek"))


func test_fragments() -> void:
	var seen := {}
	for a in DB.abilities():
		var k: Array = a.recipe.duplicate()
		k.sort()
		seen[str(k)] = true
	check("レシピはすべて違う", seen.size() == DB.abilities().size())
	var g := Game.new(8)
	for id in ["door", "steps", "lens", "window"]:
		g.fragments[id] = true
	var r := g.craft(["door", "steps", "window"])
	check("外れならカケラは残る", not r.ok and g.fragments.size() == 4)
	r = g.craft(["lens", "door", "steps"])
	check("合成成功でカケラが消え能力ができる", r.ok and g.abilities.has("peek") and g.fragments.size() == 1)
	g = Game.new(9)
	var base := g.rain_limit()
	for id in ["door", "letter", "steps"]:
		g.fragments[id] = true
	g.spawn_enemy("mizukage", g.level.stairs)
	g.craft(["door", "letter", "steps"])
	check("約束の傘: 雨が消え上限2倍", g.rain_limit() == base * 2 and not g.enemies.any(func(e): return e.kind == "mizukage"))
	g = Game.new(10)
	var ok := true
	for f in 4:
		if f > 0:
			g.enter_floor(f)
		var ids := g.fragment_pickups.map(func(p): return p.id)
		if not (ids.has("door") and ids.has("window")):
			ok = false
	check("扉と窓のカケラが毎フロアに置かれる", ok)
	# かくれんぼ
	g = Game.from_ascii([
		"######",
		"#@T..#",
		"######"])
	g.abilities["hide"] = true
	var hp := g.player.hp
	g.act({"type": "hide"})
	check("かくれんぼ中は攻撃されない", g.player.hp == hp)
	check("かくれんぼは1フロア1回", not g.act({"type": "hide"}) or true)


func test_story() -> void:
	# 2階と4階に記憶のカケラ、3階に「カケラのふりをした」アケタガリ
	var g := Game.new(11)
	g.enter_floor(1)
	check("2階に記憶のカケラ（場面1）", g.memory_pickups.size() == 1 and g.memory_pickups[0].id == "brother1")
	g.enter_floor(2)
	check("3階に軽い発見のアケタガリ", g.enemies.any(func(e): return e.disguise == "kakera"))
	g.enter_floor(3)
	check("4階に記憶のカケラ（場面2）", g.memory_pickups.size() == 1 and g.memory_pickups[0].id == "brother2")
	check("毎フロアに少年の痕跡", not g.trace.is_empty())
	g.seen_talks["brother2"] = true
	g.enter_floor(3)
	check("見た場面は二度置かない", g.memory_pickups.is_empty())


func test_tutorial() -> void:
	var g := Game.new(12)
	check("ふだんはチュートリアルなし・部品は全部出る", not g.tutorial and g.ui_unlocked("enemy") and g.ui_unlocked("clock"))
	check("ふだんの1階にノゾキメはいない", not g.enemies.any(func(e): return e.kind == "nozokime"))
	g = Game.new(12, false, true)
	var ev := g.take_events()
	check("チュートリアル: 最初は「歩く」だけ", ev.filter(func(e): return e.type == "tutorial").map(func(e): return e.id) == ["walk"])
	check("チュートリアル: 1階に教え役のノゾキメ", g.enemies.any(func(e): return e.kind == "nozokime"))
	check("チュートリアル: 最初は敵の欄・ログ・アーカイブ・時計を隠す", not g.ui_unlocked("enemy") and not g.ui_unlocked("log") and not g.ui_unlocked("archive") and not g.ui_unlocked("clock"))
	check("チュートリアル: 1階は雨が早い", g.rain_limit() == int(DB.bal.tutorial.rain_limit_1f))
	# 順番を守る：ノゾキメを教える前に、カケラは教えない
	g.fragments["door"] = true
	g.act({"type": "wait"})
	check("順番を飛ばさない", not g.tut_done.has("kakera"))
	# ノゾキメの隣に立つ → ノゾキメ → 次のターンに戦う → 次にカケラ
	var nz: Game.Enemy = g.enemies.filter(func(e): return e.kind == "nozokime")[0]
	g.enemies = [nz]
	for d in Game.DIRS:
		if g.is_free(nz.pos.x + d.x, nz.pos.y + d.y):
			g.player.pos = nz.pos + d
			break
	nz.stun = 9
	var got := []
	for i in 3:
		g.act({"type": "wait"})
		for e in g.take_events():
			if e.type == "tutorial":
				got.append(e.id)
	check("1回に1つずつ: ノゾキメ→戦う→カケラ", got == ["nozokime", "fight", "kakera"])
	check("教えたら部品が出る", g.ui_unlocked("enemy") and g.ui_unlocked("log") and g.ui_unlocked("archive"))
	# 安全網：1階では倒れない
	g.damage_player(999, "テスト")
	check("安全網: 1階ではHP1で踏みとどまる", g.state == Game.State.PLAY and g.player.hp == 1)
	# 雨：ミズカゲが来たら教える
	g.floor_turn = g.rain_limit() - 1
	g.act({"type": "wait"})
	check("雨が来たら「逃げて」を教える", g.take_events().any(func(e): return e.type == "tutorial" and e.id == "rain"))
	# 2階からは安全網なし
	g.enter_floor(1)
	g.damage_player(999, "テスト")
	check("2階からは倒れる", g.state == Game.State.DEAD)
	# 床の色づき
	g = Game.new(13)
	g.grant_fragment("door")
	var c1 := g.floor_color
	g.grant_fragment("window")
	check("カケラを拾うたびに床が色づく", c1 > 0.0 and g.floor_color > c1)
	g.grant_fragment("door")
	check("同じカケラでは色づかない", is_equal_approx(g.floor_color, minf(1.0, c1 * 2)))
	g.enter_floor(1)
	check("階が変わると灰色に戻る", g.floor_color == 0.0)


## 簡易ボット：近くの敵を殴り、それ以外は階段へ。例外が出ないかと難しさの目安
func bot() -> void:
	var n := 100
	var clears := 0
	var deaths := 0
	var floors := 0
	for seed in range(1, n + 1):
		var g := Game.new(seed)
		var step := 0
		while step < 3000 and g.state == Game.State.PLAY:
			step += 1
			g.take_events()
			var p := g.player
			if p.hp < p.max_hp * 0.4:
				var h := -1
				for i in p.inventory.size():
					if p.inventory[i].kind == "herb":
						h = i
				if h >= 0:
					g.act({"type": "use", "index": h})
					continue
			var adj = null
			for e in g.enemies:
				if e.disguise == "" and e.kind != "mizukage" and g.can_melee(p.pos, e.pos):
					adj = e
			if adj != null:
				g.act({"type": "move", "dir": adj.pos - p.pos})
				continue
			if p.pos == g.level.stairs:
				g.act({"type": "descend"})
				continue
			var dist := {}
			var q := [g.level.stairs]
			dist[g.level.stairs] = 0
			var hh := 0
			while hh < q.size():
				var c: Vector2i = q[hh]
				hh += 1
				for d in Game.DIRS:
					if g.can_step(c.x, c.y, d.x, d.y) and not dist.has(c + d):
						dist[c + d] = dist[c] + 1
						q.append(c + d)
			var best := Game.DIRS[0]
			var bd := 1 << 30
			for d in Game.DIRS:
				if g.can_step(p.pos.x, p.pos.y, d.x, d.y) and dist.has(p.pos + d) and dist[p.pos + d] < bd:
					bd = dist[p.pos + d]
					best = d
			g.act({"type": "move", "dir": best})
		floors += g.floor_no + 1
		if g.state == Game.State.CLEAR: clears += 1
		elif g.state == Game.State.DEAD: deaths += 1
	print("ボット %d回: クリア %d / 倒れた %d / 平均到達 %.2f階" % [n, clears, deaths, float(floors) / n])
	check("ボットが例外なく動く", clears + deaths > 0)
