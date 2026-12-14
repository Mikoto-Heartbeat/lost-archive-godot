extends SceneTree
## 画面写真を撮る確認用スクリプト（開発用）。
## xvfb-run godot --path . --script res://tools/screenshot.gd -- 出力フォルダ

var main: Node
var out := "/tmp/shots"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run()


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _shot(name: String) -> void:
	await _wait(3)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png(out + "/" + name + ".png")
	print("shot ", name)


func _key(k: int, shift := false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.pressed = true
	ev.shift_pressed = shift
	root.push_input(ev)
	var up := ev.duplicate()
	up.pressed = false
	root.push_input(up)


func _run() -> void:
	await _wait(10)
	await _shot("01_title")
	_key(KEY_ENTER)
	await _wait(20)
	for i in 4:
		_key(KEY_ENTER)
		await _wait(5)
	await _wait(60)
	await _shot("02_opening")
	# 選択肢まで進める
	for i in 30:
		if main.talk._choosing:
			break
		_key(KEY_ENTER)
		await _wait(4)
		_key(KEY_ENTER)
		await _wait(40)
	await _shot("03_choice")
	_key(KEY_1)
	await _wait(30)
	main.talk.skip()
	await _wait(20)
	var g: Game = main.game
	# 敵を近くに置いて戦闘の様子
	g.player.inventory.append({"kind": "book", "charges": 1, "effect": 1})
	var p := g.player.pos
	for d in Game.DIRS:
		if g.is_free(p.x + d.x * 2, p.y + d.y * 2) and g.is_free(p.x + d.x, p.y + d.y):
			var e := g.spawn_enemy("tsutsuki", p + d * 2)
			e.awake = true
			break
	g.plan_intents()
	main.play.refresh()
	await _wait(5)
	await _shot("04_play")
	_key(KEY_S)
	await _wait(2)
	await _shot("05_hit")
	await _wait(30)
	_key(KEY_TAB)
	g.fragments["door"] = true
	g.fragments["steps"] = true
	main.archive.refresh()
	await _wait(10)
	await _shot("06_archive")
	_key(KEY_TAB)
	await _wait(10)
	# 記憶のカケラ・場面2
	main._play_talk("brother2")
	for i in 6:
		_key(KEY_ENTER)
		await _wait(50)
	await _shot("07_brother2")
	main.talk.skip()
	await _wait(10)
	g.damage_player(999, "テスト")
	main.play._drain()
	await _wait(80)
	await _shot("08_dead")
	quit()
