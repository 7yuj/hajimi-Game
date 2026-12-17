extends PanelContainer
## 舰载战术简报卡片：斜切航电边框、角标光饰、16:9 实机图视口与色标说明行。

const UI := preload("res://scripts/ui/ui_tokens.gd")
const BOLD := preload("res://assets/fonts/hajimi-ui-bold.otf")
const EMPTY := preload("res://ui/theme/empty_button.tres")

var _accent: Color = UI.CYAN
var _frame: Control


func setup(index_tag: String, title_text: String, eng_tag: String, accent_color: Color,
		image_path: String, caption: String, items: Array[Dictionary]) -> void:
	_accent = accent_color
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", EMPTY)

	_frame = Control.new()
	_frame.show_behind_parent = true
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame.draw.connect(_draw_card_frame)

	var is_mobile := OS.has_feature("mobile")
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 10 if is_mobile else 12)
	pad.add_theme_constant_override("margin_right", 10 if is_mobile else 12)
	pad.add_theme_constant_override("margin_top", 7 if is_mobile else 9)
	pad.add_theme_constant_override("margin_bottom", 7 if is_mobile else 9)
	add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4 if is_mobile else 6)
	pad.add_child(col)

	# 顶栏：序号胶囊 + 粗体标题 + 英文微标
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	col.add_child(head)

	var badge := PanelContainer.new()
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color(_accent, 0.16)
	bstyle.border_color = Color(_accent, 0.85)
	bstyle.set_border_width_all(1)
	bstyle.set_corner_radius_all(2)
	bstyle.content_margin_left = 6
	bstyle.content_margin_right = 6
	bstyle.content_margin_top = 1
	bstyle.content_margin_bottom = 1
	badge.add_theme_stylebox_override("panel", bstyle)
	var b_lbl := Label.new()
	b_lbl.text = index_tag
	b_lbl.add_theme_font_override("font", BOLD)
	b_lbl.add_theme_font_size_override("font_size", 12 if is_mobile else UI.font_size(12))
	b_lbl.add_theme_color_override("font_color", _accent)
	badge.add_child(b_lbl)
	head.add_child(badge)

	var t_lbl := Label.new()
	t_lbl.text = title_text
	t_lbl.add_theme_font_override("font", BOLD)
	t_lbl.add_theme_font_size_override("font_size", 18 if is_mobile else UI.font_size(17))
	t_lbl.add_theme_color_override("font_color", UI.TEXT)
	head.add_child(t_lbl)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)

	var e_lbl := Label.new()
	e_lbl.text = eng_tag
	e_lbl.add_theme_font_size_override("font_size", 11 if is_mobile else UI.font_size(11))
	e_lbl.add_theme_color_override("font_color", Color(_accent, 0.72))
	head.add_child(e_lbl)

	# 实机预览图视口（2.4:1 宽幅定向取景 + 细发光边 + 四角瞄准框 + 底部半透说明条）
	var shot_h := 106 if is_mobile else 146
	var shot_box := PanelContainer.new()
	shot_box.custom_minimum_size = Vector2(0, shot_h)
	shot_box.clip_contents = true
	var sstyle := StyleBoxFlat.new()
	sstyle.bg_color = Color("#050912")
	sstyle.border_color = Color(_accent, 0.48)
	sstyle.set_border_width_all(1)
	sstyle.set_corner_radius_all(2)
	shot_box.add_theme_stylebox_override("panel", sstyle)
	col.add_child(shot_box)

	var shot_stack := Control.new()
	shot_stack.custom_minimum_size = Vector2(0, shot_h - 2)
	shot_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shot_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shot_box.add_child(shot_stack)

	var tex_rect := TextureRect.new()
	tex_rect.texture = _load_texture_safe(image_path)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shot_stack.add_child(tex_rect)

	var reticle := Control.new()
	reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reticle.draw.connect(_draw_viewport_reticle.bind(reticle))
	shot_stack.add_child(reticle)

	var cap_bar := ColorRect.new()
	cap_bar.color = Color("#060a14", 0.76)
	cap_bar.anchor_left = 0.0
	cap_bar.anchor_right = 1.0
	cap_bar.anchor_top = 1.0
	cap_bar.anchor_bottom = 1.0
	cap_bar.offset_top = -24.0
	cap_bar.offset_bottom = 0.0
	cap_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shot_stack.add_child(cap_bar)

	var cap_lbl := Label.new()
	cap_lbl.text = caption
	cap_lbl.add_theme_font_size_override("font_size", 12 if is_mobile else UI.font_size(11))
	cap_lbl.add_theme_color_override("font_color", Color("#dce4f5", 0.92))
	cap_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cap_lbl.clip_text = true
	cap_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cap_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cap_lbl.offset_left = 8.0
	cap_lbl.offset_right = -8.0
	cap_bar.add_child(cap_lbl)

	# 分隔细线
	var sep := ColorRect.new()
	sep.color = Color(_accent, 0.22)
	sep.custom_minimum_size.y = 1.0
	col.add_child(sep)

	# 色标图例条目
	var list_box := VBoxContainer.new()
	list_box.add_theme_constant_override("separation", 4)
	list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(list_box)

	for i in items.size():
		var item: Dictionary = items[i]
		var row_panel := PanelContainer.new()
		row_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var rstyle := StyleBoxFlat.new()
		rstyle.bg_color = Color("#121d33", 0.58 if i % 2 == 0 else 0.32)
		rstyle.set_corner_radius_all(2)
		rstyle.content_margin_left = 7
		rstyle.content_margin_right = 7
		rstyle.content_margin_top = 3
		rstyle.content_margin_bottom = 3
		row_panel.add_theme_stylebox_override("panel", rstyle)
		list_box.add_child(row_panel)

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row_panel.add_child(hbox)

		var swatch_wrap := CenterContainer.new()
		swatch_wrap.custom_minimum_size = Vector2(14, 18)
		hbox.add_child(swatch_wrap)

		var swatch := Panel.new()
		swatch.custom_minimum_size = Vector2(11, 11)
		var sw_col: Color = item.get("color", _accent)
		var sw_style := StyleBoxFlat.new()
		sw_style.bg_color = sw_col
		sw_style.border_color = sw_col.lightened(0.35)
		sw_style.set_border_width_all(1)
		sw_style.set_corner_radius_all(2)
		swatch.add_theme_stylebox_override("panel", sw_style)
		swatch_wrap.add_child(swatch)

		var text_col := VBoxContainer.new()
		text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_col.add_theme_constant_override("separation", 1)
		hbox.add_child(text_col)

		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 6)
		text_col.add_child(title_row)

		var name_lbl := Label.new()
		name_lbl.text = String(item.get("name", ""))
		name_lbl.add_theme_font_override("font", BOLD)
		name_lbl.add_theme_font_size_override("font_size", 14 if is_mobile else UI.font_size(13))
		name_lbl.add_theme_color_override("font_color", sw_col.lerp(UI.TEXT, 0.32))
		title_row.add_child(name_lbl)

		var tag_txt := String(item.get("tag", ""))
		if not tag_txt.is_empty():
			var tag_lbl := Label.new()
			tag_lbl.text = "· %s" % tag_txt
			tag_lbl.add_theme_font_size_override("font_size", 12 if is_mobile else UI.font_size(11))
			tag_lbl.add_theme_color_override("font_color", item.get("tag_color", sw_col))
			title_row.add_child(tag_lbl)

		var desc_lbl := Label.new()
		desc_lbl.text = String(item.get("desc", ""))
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_font_size_override("font_size", 13 if is_mobile else UI.font_size(12))
		desc_lbl.add_theme_color_override("font_color", UI.SECONDARY.lerp(UI.TEXT, 0.25))
		text_col.add_child(desc_lbl)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_instance_valid(_frame):
		_frame.queue_redraw()


func _draw_card_frame() -> void:
	var w := size.x - 1.0
	var h := size.y - 1.0
	if w <= 20.0 or h <= 20.0:
		return
	var cut := 14.0
	var poly := PackedVector2Array([
		Vector2(0.5, 0.5),
		Vector2(w - cut, 0.5),
		Vector2(w, cut + 0.5),
		Vector2(w, h),
		Vector2(cut + 0.5, h),
		Vector2(0.5, h - cut),
	])
	_frame.draw_colored_polygon(poly, Color("#0a1222", 0.94))
	# 顶部柔和航电晕染带
	var header_poly := PackedVector2Array([
		Vector2(1.0, 1.0),
		Vector2(w - cut, 1.0),
		Vector2(w - 1.0, cut + 1.0),
		Vector2(w - 1.0, 42.0),
		Vector2(1.0, 42.0),
	])
	_frame.draw_colored_polygon(header_poly, Color(_accent, 0.08))

	var outline := poly.duplicate()
	outline.append(poly[0])
	_frame.draw_polyline(outline, Color(_accent, 0.42), 1.0, true)

	# 顶部左段高亮光条 + 战术角标
	_frame.draw_line(Vector2(1.0, 1.5), Vector2(minf(84.0, w - cut - 4.0), 1.5), _accent, 3.0, true)
	_frame.draw_line(Vector2(1.5, 1.0), Vector2(1.5, 18.0), _accent, 2.0, true)
	_frame.draw_line(Vector2(w - 18.0, h - 1.0), Vector2(w - 0.5, h - 1.0), Color(_accent, 0.85), 2.0, true)
	_frame.draw_line(Vector2(w - 1.0, h - 18.0), Vector2(w - 1.0, h - 0.5), Color(_accent, 0.85), 2.0, true)


func _draw_viewport_reticle(ctrl: Control) -> void:
	var w := ctrl.size.x
	var h := ctrl.size.y
	if w <= 24.0 or h <= 24.0:
		return
	var col := Color(_accent, 0.72)
	var m := 6.0
	var leg := 10.0
	# 左上
	ctrl.draw_line(Vector2(m, m), Vector2(m + leg, m), col, 1.5)
	ctrl.draw_line(Vector2(m, m), Vector2(m, m + leg), col, 1.5)
	# 右上
	ctrl.draw_line(Vector2(w - m, m), Vector2(w - m - leg, m), col, 1.5)
	ctrl.draw_line(Vector2(w - m, m), Vector2(w - m, m + leg), col, 1.5)
	# 左下（位于字幕条上方）
	var by := h - 28.0
	ctrl.draw_line(Vector2(m, by), Vector2(m + leg, by), col, 1.5)
	ctrl.draw_line(Vector2(m, by), Vector2(m, by - leg), col, 1.5)
	# 右下
	ctrl.draw_line(Vector2(w - m, by), Vector2(w - m - leg, by), col, 1.5)
	ctrl.draw_line(Vector2(w - m, by), Vector2(w - m, by - leg), col, 1.5)


static func _load_texture_safe(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var loaded := ResourceLoader.load(res_path)
		if loaded is Texture2D:
			return loaded as Texture2D
	var abs_path := ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_path):
		var img := Image.load_from_file(abs_path)
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
	return null
