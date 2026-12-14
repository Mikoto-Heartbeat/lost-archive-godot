class_name UiKit
extends RefCounted
## 画面部品の共通の見た目。手描きレイアウト案の「太い枠の箱」を、暗い塔の色で作る。


static func box_style(alpha := 0.82, border := Color(0.78, 0.8, 0.86, 0.55)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.055, 0.07, alpha)
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


static func panel(parent: Control, rect: Rect2) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", box_style())
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(p)
	return p


static func label(parent: Control, pos: Vector2, text := "", size_px := 22, col := Color(0.9, 0.9, 0.92)) -> Label:
	var l := Label.new()
	l.position = pos
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", col)
	parent.add_child(l)
	return l


static func button(parent: Control, rect: Rect2, text: String, size_px := 24) -> Button:
	var b := Button.new()
	b.position = rect.position
	b.size = rect.size
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size_px)
	var n := box_style(0.9)
	var h := box_style(0.95, Color(1, 0.92, 0.7, 0.9))
	h.bg_color = Color(0.14, 0.14, 0.17, 0.95)
	var p := box_style(0.95, Color(1, 0.92, 0.7, 1))
	p.bg_color = Color(0.25, 0.23, 0.2, 0.95)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("disabled", n)
	parent.add_child(b)
	return b


## 仮絵の紙カード。白い紙に描いた下絵をそのまま見せる（差し替えやすいよう画像1枚だけ）
static func paper_card(parent: Control, rect: Rect2) -> TextureRect:
	var card := Panel.new()
	card.position = rect.position
	card.size = rect.size
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.9, 0.89, 0.85)
	sb.border_color = Color(0.2, 0.2, 0.25)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(3)
	card.add_theme_stylebox_override("panel", sb)
	parent.add_child(card)
	var tr := TextureRect.new()
	tr.position = Vector2(8, 8)
	tr.size = rect.size - Vector2(16, 16)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card.add_child(tr)
	var tag := label(card, Vector2(rect.size.x - 52, rect.size.y - 30), "仮絵", 16, Color(0.4, 0.4, 0.45))
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr
