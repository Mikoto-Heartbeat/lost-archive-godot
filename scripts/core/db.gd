class_name DB
extends RefCounted
## データ表の読み込み。数値は data/balance.json、カケラと能力は data/fragments.json。
## プログラムに数値を直書きしない（調整はJSONだけで済む）。

const BALANCE_PATH := "res://data/balance.json"
const FRAGMENTS_PATH := "res://data/fragments.json"

static var bal: Dictionary = {}
static var frag: Dictionary = {}


static func ensure() -> void:
	if bal.is_empty():
		reload()


static func reload() -> void:
	bal = _load(BALANCE_PATH)
	frag = _load(FRAGMENTS_PATH)


static func _load(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("読み込めない: " + path)
		return {}
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("JSONが壊れている: " + path)
		return {}
	return data


static func enemy(kind: String) -> Dictionary:
	return bal.enemies[kind]


static func item(kind: String) -> Dictionary:
	return bal.items[kind]


static func floors() -> Array:
	return bal.floors


static func fragment(id: String) -> Dictionary:
	return frag.fragments[id]


static func fragment_ids() -> Array:
	return frag.fragment_order


static func abilities() -> Array:
	return frag.abilities


static func ability(id: String) -> Dictionary:
	for a in frag.abilities:
		if a.id == id:
			return a
	return {}


## 3つのカケラに合うレシピを探す（順番は問わない）
static func find_recipe(ids: Array) -> Dictionary:
	if ids.size() != 3:
		return {}
	var uniq := {}
	for i in ids:
		uniq[i] = true
	if uniq.size() != 3:
		return {}
	for a in frag.abilities:
		var ok := true
		for r in a.recipe:
			if not ids.has(r):
				ok = false
		if ok:
			return a
	return {}
