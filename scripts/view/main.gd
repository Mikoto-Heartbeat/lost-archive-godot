extends Node
## 画面の切り替え役。タイトル → オープニング（落下・店員）→ 探索 ⇄ 会話・アーカイブ → クリア／倒れた。
## 桜井：最初の3分で面白さを伝える。タイトルは決定1回で始まり、会話はいつでもEscで飛ばせる。
## 倒れたら、ボタン1つですぐ1階からやり直せる（リトライは迅速に）。

var game: Game
var audio: Audio
var ui: Control
var title: Control
var play: PlayScreen
var talk: TalkView
var archive: ArchiveView
var end_panel: Control
var _end_label: Label
var _queue: Array = []
var _mode := "title"
var font_talk: Font


func _ready() -> void:
	DB.ensure()
	randomize()
	font_talk = load("res://assets/fonts/KleeOne-Regular.ttf")
	audio = Audio.new()
	add_child(audio)
	var layer := CanvasLayer.new()
	add_child(layer)
	ui = Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(ui)

	play = PlayScreen.new()
	play.audio = audio
	ui.add_child(play)
	play.story.connect(_on_story)
	play.open_archive.connect(_open_archive)

	archive = ArchiveView.new()
	archive.audio = audio
	ui.add_child(archive)
	archive.visible = false
	archive.closed.connect(func(): _set_mode("play"))
	archive.crafted.connect(_on_crafted)

	talk = TalkView.new()
	talk.audio = audio
	talk.font_talk = font_talk
	ui.add_child(talk)
	talk.visible = false
	talk.finished.connect(_on_talk_finished)

	_build_end()
	_build_title()
	_set_mode("title")


# ───────── タイトル ─────────

func _build_title() -> void:
	title = Control.new()
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(title)
	var bg := TextureRect.new()
	bg.texture = load("res://assets/img/bg/title_bg.jpg")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	title.add_child(bg)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.35)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.add_child(shade)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/img/bg/title_logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.position = Vector2(560, 120)
	logo.size = Vector2(800, 594)
	title.add_child(logo)
	var start := UiKit.button(title, Rect2(760, 760, 400, 90), "はじめる", 36)
	start.pressed.connect(_start)
	UiKit.label(title, Vector2(700, 870), "Enter / クリックで始まる　　会話は Esc で飛ばせる", 22, Color(1, 1, 1, 0.75))
	UiKit.label(title, Vector2(30, 1030), "モック版 ／ 絵は仮絵です", 18, Color(1, 1, 1, 0.5))


func _start() -> void:
	audio.sfx("map_menu")
	game = Game.new(randi(), false, true)  # 新しく始めるときはチュートリアルあり
	play.bind(game)
	archive.game = game
	_queue.clear()
	play._drain()  # 1階に入った出来事（最初のチュートリアル「歩く」など）を、オープニングのあとに回す
	play.refresh()
	_play_talk("opening")


# ───────── 画面の切り替え ─────────

func _set_mode(m: String) -> void:
	_mode = m
	title.visible = m == "title"
	talk.visible = m == "talk"
	archive.visible = m == "archive"
	end_panel.visible = m == "end"
	play.visible = m in ["play", "archive", "end"] or (m == "talk" and talk.overlay)
	play.active = m == "play"
	if m == "title":
		audio.bgm("rain")
		audio.rain(0.3)
	if m == "play":
		audio.bgm("rain" if game.rain_level() == "storm" else "explore")
		audio.rain({"light": 0.25, "heavy": 0.6, "storm": 0.9}[game.rain_level()])
		play._grace_until = Time.get_ticks_msec() + 250
		play.refresh()
		_flush_queue()


func _play_talk(id: String) -> void:
	talk.overlay = id.begins_with("tut_")  # チュートリアルは探索画面に重ねる
	_set_mode("talk")
	talk.play(id)


func _on_talk_finished(_choices: Array) -> void:
	if game.state == Game.State.CLEAR:
		_show_end(true)
		return
	_set_mode("play")


func _on_story(e: Dictionary) -> void:
	_queue.append(e)
	if _mode == "play":
		_flush_queue.call_deferred()


func _flush_queue() -> void:
	if _mode != "play" or _queue.is_empty():
		return
	var e: Dictionary = _queue.pop_front()
	match e.type:
		"talk":
			audio.sfx("find_kakera", 0.8)
			_play_talk(e.id)
		"clear":
			_queue.clear()
			_play_talk("clear")
		"dead":
			_queue.clear()
			play.active = false
			await get_tree().create_timer(0.6).timeout  # やられ演出は短く
			_show_end(false)
		"trace":
			audio.sfx("find_kakera", 0.6)
			_flush_queue()
		"tutorial":
			_play_talk("tut_" + e.id)
		_:
			_flush_queue()


func _open_archive() -> void:
	play.tutorial_pressed("archive")
	_set_mode("archive")
	archive.open()


## 能力ができた瞬間に、一言だけの短い会話（CRF-06）
func _on_crafted(id: String) -> void:
	var a := DB.ability(id)
	audio.sfx("skill_opened")
	talk.overlay = false
	_set_mode("talk")
	talk.play_data({
		"title": "能力「%s」" % a.name,
		"bgm": "talk",
		"lines": [
			{"flash": true},
			{"narr": "カケラが重なり、ひとつの光になる。能力「%s」" % a.name, "light": {"color": "white", "bright": 0.8, "fx": "breathe"}},
			{"who": "ユメ", "think": a.line, "fade": true},
		],
	})


# ───────── 終わりの画面（UI-07） ─────────

func _build_end() -> void:
	end_panel = Control.new()
	end_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.add_child(end_panel)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	end_panel.add_child(dim)
	var p := UiKit.panel(end_panel, Rect2(460, 300, 1000, 440))
	_end_label = UiKit.label(p, Vector2(40, 30), "", 30)
	_end_label.size = Vector2(920, 280)
	_end_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	UiKit.button(p, Rect2(40, 320, 420, 90), "もう一度 [R]", 30).pressed.connect(_retry)
	UiKit.button(p, Rect2(540, 320, 420, 90), "タイトルへ [Esc]", 26).pressed.connect(func(): _set_mode("title"))


func _show_end(cleared: bool) -> void:
	var g := game
	if cleared:
		_end_label.text = "灰色の階・クリア\n\n足跡と、耳に髪をかける影。\n能力 %d つ ／ カケラ %d つ ／ %d ターン" % [g.abilities.size(), g.fragments.size(), g.total_turns]
		audio.bgm("talk")
	else:
		_end_label.text = "目の前が暗くなった……\n\n%dF で倒れた。\nアーカイブ（カケラと能力）は残っている。レベルと持ち物は最初から。" % [g.floor_no + 1]
		audio.bgm("")
		audio.rain(0.5)
	_set_mode("end")


func _retry() -> void:
	if game.state == Game.State.CLEAR:
		_start()
		return
	game.restart_run()
	play.bind(game)
	_set_mode("play")


func _unhandled_key_input(ev: InputEvent) -> void:
	if not ev.is_pressed() or ev.is_echo():
		return
	var k := (ev as InputEventKey).keycode
	if _mode == "title" and (k == KEY_ENTER or k == KEY_SPACE or k == KEY_Z or k == KEY_KP_ENTER):
		_start()
	elif _mode == "end" and k == KEY_R:
		_retry()
	elif _mode == "end" and k == KEY_ESCAPE:
		_set_mode("title")
