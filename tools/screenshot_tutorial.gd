extends SceneTree
## チュートリアルの画面写真を撮る確認用スクリプト（開発用）。
## xvfb-run godot --path . --script res://tools/screenshot_tutorial.gd -- 出力フォルダ

var main: Node
var out := "/tmp/shots_tut"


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
	root.get_viewport().get_texture().get_image().save_png(out + "/" + name + ".png")
	print("shot ", name)


func _key(k: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = k
	ev.pressed = true
	root.push_input(ev)
	var up := ev.duplicate()
	up.pressed = false
	root.push_input(up)


func _talk_to_end() -> void:
	for i in 40:
		if main._mode != "talk":
			return
		_key(KEY_ENTER)
		await _wait(8)


func _run() -> void:
	await _wait(10)
	_key(KEY_ENTER)
	await _wait(20)
	main.talk.skip()  # オープニングを飛ばす
	await _wait(30)
	for i in 3:
		_key(KEY_ENTER)
		await _wait(30)
	await _shot("t1_walk_talk")
	await _talk_to_end()
	await _wait(60)
	await _shot("t2_walk_glow")
	var g: Game = main.game
	# 教え役のノゾキメの隣へ
	var nz: Game.Enemy = g.enemies.filter(func(e): return e.kind == "nozokime")[0]
	for d in Game.DIRS:
		if g.is_free(nz.pos.x + d.x * 2, nz.pos.y + d.y * 2):
			g.player.pos = nz.pos + d * 2
			break
	nz.stun = 20
	g.update_visibility()
	main.play._grace_until = 0
	main.play._do({"type": "wait"})
	await _wait(40)
	_key(KEY_ENTER)
	await _wait(60)
	await _shot("t3_nozokime_talk")
	await _talk_to_end()
	await _wait(10)
	main.play._grace_until = 0
	main.play._do({"type": "wait"})
	await _wait(40)
	await _talk_to_end()
	await _wait(80)
	await _shot("t4_after_fight")
	# カケラを拾う
	g.grant_fragment("door")
	main.play._grace_until = 0
	main.play._do({"type": "wait"})
	await _wait(40)
	await _talk_to_end()
	await _wait(150)
	await _shot("t5_kakera_color")
	g.grant_fragment("window")
	await _wait(150)
	await _shot("t6_kakera_color2")
	g.floor_turn = g.rain_limit() - 1
	main.play._grace_until = 0
	main.play._do({"type": "wait"})
	await _wait(40)
	_key(KEY_ENTER)
	await _wait(60)
	await _shot("t7_rain_talk")
	await _talk_to_end()
	await _wait(60)
	await _shot("t8_rain_glow")
	quit()
