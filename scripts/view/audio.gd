class_name Audio
extends Node
## 音の係。BGM・雨の環境音・効果音。
## 効果音はプレイヤーへの影響の大きさで音量に差をつける（桜井：効果音の優先順位）。
## 被弾 > 攻撃 > カケラ・能力 > 階段 > 拾う > 足音。足音はいちばん小さく、毎回少し高さを揺らす。

const BGM := {
	"explore": "res://assets/bgm/explore.ogg",
	"talk": "res://assets/bgm/talk.ogg",
	"rain": "res://assets/bgm/rain.ogg",
}
const SFX := {
	"player_attack": ["res://assets/sfx/player_attack.mp3", -2.0],
	"enemy_attack": ["res://assets/sfx/enemy_attack.mp3", 0.0],
	"miss": ["res://assets/sfx/miss.mp3", -6.0],
	"find_kakera": ["res://assets/sfx/find_kakera.mp3", -2.0],
	"skill_opened": ["res://assets/sfx/skill_opened.mp3", -3.0],
	"skill_use": ["res://assets/sfx/skill_use.mp3", -6.0],
	"stairs": ["res://assets/sfx/stairs.mp3", -4.0],
	"map_menu": ["res://assets/sfx/map_menu.mp3", -8.0],
	"cancel": ["res://assets/sfx/cancel.mp3", -8.0],
	"error": ["res://assets/sfx/error_short.mp3", -10.0],
	"footstep01": ["res://assets/sfx/footstep01.mp3", -20.0],
	"footstep02": ["res://assets/sfx/footstep02.mp3", -20.0],
	"voice": ["res://assets/sfx/voice.mp3", -16.0],
}
const RAIN_AMB := "res://assets/sfx/rain_dungeon.mp3"

var _bgm_a := AudioStreamPlayer.new()
var _bgm_b := AudioStreamPlayer.new()
var _amb := AudioStreamPlayer.new()
var _sfx: Array[AudioStreamPlayer] = []
var _cache := {}
var _bgm_name := ""
var _step_flip := false
var master_db := 0.0


func _ready() -> void:
	for p in [_bgm_a, _bgm_b, _amb]:
		add_child(p)
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_sfx.append(p)
	_amb.stream = _load_loop(RAIN_AMB)
	_amb.volume_db = -80.0


func _load_loop(path: String) -> AudioStream:
	var s: AudioStream = load(path)
	if s is AudioStreamOggVorbis or s is AudioStreamMP3:
		s.loop = true
	return s


## BGMを切り替える（クロスフェード）。"" で止める
func bgm(name: String, fade := 0.8) -> void:
	if name == _bgm_name:
		return
	_bgm_name = name
	var old := _bgm_a
	_bgm_a = _bgm_b
	_bgm_b = old
	if old.playing:
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -60.0, fade)
		tw.tween_callback(old.stop)
	if name == "" or not BGM.has(name):
		return
	if not _cache.has(name):
		_cache[name] = _load_loop(BGM[name])
	_bgm_a.stream = _cache[name]
	_bgm_a.volume_db = -60.0
	_bgm_a.play()
	create_tween().tween_property(_bgm_a, "volume_db", -10.0 + master_db, fade)


## 雨の環境音の強さ（0〜1）。無音にはしない場面でも 0 を渡せば止まる
func rain(level: float, fade := 1.0) -> void:
	if level > 0.0 and not _amb.playing:
		_amb.play()
	var target := -80.0 if level <= 0.0 else lerpf(-30.0, -8.0, clampf(level, 0.0, 1.0)) + master_db
	var tw := create_tween()
	tw.tween_property(_amb, "volume_db", target, fade)
	if level <= 0.0:
		tw.tween_callback(_amb.stop)


func sfx(name: String, pitch := 1.0) -> void:
	if not SFX.has(name):
		return
	var entry: Array = SFX[name]
	if not _cache.has(name):
		_cache[name] = load(entry[0])
	for p in _sfx:
		if not p.playing:
			p.stream = _cache[name]
			p.volume_db = entry[1] + master_db
			p.pitch_scale = pitch
			p.play()
			return


func footstep() -> void:
	_step_flip = not _step_flip
	sfx("footstep01" if _step_flip else "footstep02", randf_range(0.9, 1.1))
