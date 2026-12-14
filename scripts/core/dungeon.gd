class_name Dungeon
extends RefCounted
## フロア自動生成（EXP-01）。マップを4×3の区画に分け、各区画に部屋を1つ置き、
## 全部屋を通路でつなぎ、1〜3本の通路を足して回り道を作る。

const W := 40
const H := 28
const WALL := 0
const FLOOR := 1
const COLS := 4
const ROWS := 3

var tiles := PackedByteArray()
var rooms: Array[Rect2i] = []
var stairs := Vector2i.ZERO


static func idx(x: int, y: int) -> int:
	return y * W + x


static func in_bounds(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < W and y < H


static func empty() -> Dungeon:
	var d := Dungeon.new()
	d.tiles.resize(W * H)
	d.tiles.fill(WALL)
	return d


static func generate(rng: Rng) -> Dungeon:
	var d := empty()
	var cw := W / COLS
	var ch := H / ROWS
	for r in ROWS:
		for c in COLS:
			var w := rng.rint(4, cw - 3)
			var h := rng.rint(3, ch - 3)
			var x := c * cw + rng.rint(1, cw - 1 - w)
			var y := r * ch + rng.rint(1, ch - 1 - h)
			d.rooms.append(Rect2i(x, y, w, h))
			for yy in range(y, y + h):
				for xx in range(x, x + w):
					d.tiles[idx(xx, yy)] = FLOOR

	# 全域木（ランダム探索）で全部屋をつなぎ、さらに数本の通路を足してループを作る
	var edges := {}
	var visited := {rng.rint(0, d.rooms.size() - 1): true}
	while visited.size() < d.rooms.size():
		var frontier: Array = []
		for v in visited.keys():
			for n in _neighbors(v):
				if not visited.has(n):
					frontier.append([v, n])
		var e: Array = rng.pick(frontier)
		edges[_key(e[0], e[1])] = true
		visited[e[1]] = true
	var extra := rng.rint(1, 3)
	while extra > 0:
		var a := rng.rint(0, d.rooms.size() - 1)
		edges[_key(a, rng.pick(_neighbors(a)))] = true
		extra -= 1

	for k in edges.keys():
		var a: int = k.x
		var b: int = k.y
		d._carve(d.rooms[a], d.rooms[b], b - a == 1, rng)

	var sr: Rect2i = rng.pick(d.rooms)
	d.stairs = Vector2i(rng.rint(sr.position.x, sr.end.x - 1), rng.rint(sr.position.y, sr.end.y - 1))
	return d


static func _key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


static func _neighbors(i: int) -> Array:
	var c := i % COLS
	var r := i / COLS
	var out := []
	if c > 0: out.append(i - 1)
	if c < COLS - 1: out.append(i + 1)
	if r > 0: out.append(i - COLS)
	if r < ROWS - 1: out.append(i + COLS)
	return out


func _set_floor(x: int, y: int) -> void:
	tiles[idx(x, y)] = FLOOR


func _carve(a: Rect2i, b: Rect2i, horizontal: bool, rng: Rng) -> void:
	if horizontal:
		# a が左、b が右
		var ay := rng.rint(a.position.y, a.end.y - 1)
		var by := rng.rint(b.position.y, b.end.y - 1)
		var mid := rng.rint(a.end.x, b.position.x - 1)
		for x in range(a.end.x, mid + 1): _set_floor(x, ay)
		for y in range(mini(ay, by), maxi(ay, by) + 1): _set_floor(mid, y)
		for x in range(mid, b.position.x): _set_floor(x, by)
	else:
		# a が上、b が下
		var ax := rng.rint(a.position.x, a.end.x - 1)
		var bx := rng.rint(b.position.x, b.end.x - 1)
		var mid := rng.rint(a.end.y, b.position.y - 1)
		for y in range(a.end.y, mid + 1): _set_floor(ax, y)
		for x in range(mini(ax, bx), maxi(ax, bx) + 1): _set_floor(x, mid)
		for y in range(mid, b.position.y): _set_floor(bx, y)


func room_at(x: int, y: int) -> int:
	for i in rooms.size():
		if rooms[i].has_point(Vector2i(x, y)):
			return i
	return -1


func is_floor(x: int, y: int) -> bool:
	return in_bounds(x, y) and tiles[idx(x, y)] == FLOOR
