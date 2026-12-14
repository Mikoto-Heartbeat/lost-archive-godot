class_name Rng
extends RefCounted
## 再現できる乱数（同じシードなら同じダンジョン）。
## ブラウザ試作（TypeScript）の mulberry32 と同じ計算なので、同じシードなら同じ並びになる。

const MASK := 0xFFFFFFFF
var s: int


func _init(seed_value: int) -> void:
	s = seed_value & MASK


static func _imul(a: int, b: int) -> int:
	return (a * b) & MASK


func next() -> float:
	s = (s + 0x6D2B79F5) & MASK
	var t := s
	t = _imul(t ^ (t >> 15), t | 1)
	t = (t ^ ((t + _imul(t ^ (t >> 7), t | 61)) & MASK)) & MASK
	return float((t ^ (t >> 14)) & MASK) / 4294967296.0


## lo 以上 hi 以下の整数
func rint(lo: int, hi: int) -> int:
	return lo + int(floor(next() * (hi - lo + 1)))


func chance(p: float) -> bool:
	return next() < p


func pick(arr: Array):
	return arr[int(floor(next() * arr.size()))]


func shuffle(arr: Array) -> Array:
	for i in range(arr.size() - 1, 0, -1):
		var j := int(floor(next() * (i + 1)))
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
	return arr
