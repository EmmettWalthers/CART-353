extends ScrollContainer
## PRESENTATION ONLY for flight rows created by main.gd.
## Styles Label + action buttons. Does not change gameplay values.

@export var plane_icon: Texture2D
@export var landing_icon: Texture2D
@export var hold_icon: Texture2D
@export var resume_icon: Texture2D
@export var divert_icon: Texture2D
@export var negotiate_icon: Texture2D
@export var emergency_icon: Texture2D
@export var hijack_icon: Texture2D
@export var pixel_font: Font

var _blink_labels: Array[Label] = []
var _blink_on := true

var _btn_normal: StyleBoxFlat
var _btn_hover: StyleBoxFlat
var _btn_pressed: StyleBoxFlat
var _btn_disabled: StyleBoxFlat
var _btn_focus: StyleBoxFlat


func _ready() -> void:
	_build_button_styles()
	call_deferred("_prepare_flight_list")
	var blink := Timer.new()
	blink.wait_time = 0.45
	blink.autostart = true
	blink.timeout.connect(_on_blink_tick)
	add_child(blink)


func _build_button_styles() -> void:
	_btn_normal = _make_btn_style(Color(0, 0, 0, 1), Color(1, 1, 1, 1))
	_btn_hover = _make_btn_style(Color(1, 1, 1, 1), Color(1, 1, 1, 1))
	_btn_pressed = _make_btn_style(Color(0.75, 0.75, 0.75, 1), Color(1, 1, 1, 1))
	_btn_disabled = _make_btn_style(Color(0.08, 0.08, 0.08, 1), Color(0.35, 0.35, 0.35, 1))
	_btn_focus = StyleBoxFlat.new()
	_btn_focus.bg_color = Color(0, 0, 0, 0)
	_btn_focus.set_border_width_all(2)
	_btn_focus.border_color = Color(1, 1, 1, 1)


func _make_btn_style(bg: Color, border: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_border_width_all(2)
	s.border_color = border
	s.set_corner_radius_all(0)
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


func _make_row_icon(tex: Texture2D, size: float) -> TextureRect:
	var icon := TextureRect.new()
	icon.texture = tex
	icon.custom_minimum_size = Vector2(size, size)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.modulate = Color(1, 1, 1, 1)
	return icon


func _prepare_flight_list() -> void:
	var flight_list: VBoxContainer = get_node("../PlanesList")
	flight_list.reparent($FlightPadding)
	flight_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flight_list.add_theme_constant_override("separation", 10)
	flight_list.child_entered_tree.connect(_on_row_added)
	for row in flight_list.get_children():
		_on_row_added(row)


func _on_row_added(row: Node) -> void:
	_style_row.call_deferred(row)


func _style_row(row: Node) -> void:
	if not is_instance_valid(row) or row.is_queued_for_deletion():
		return
	if not row is HBoxContainer:
		return
	if not row.has_meta("flight_row"):
		return

	var label: Label = null
	var buttons: Array[Button] = []
	for child in row.get_children():
		if child is Label and label == null:
			label = child
		elif child is Button:
			buttons.append(child)
	if label == null or buttons.is_empty():
		return

	row.custom_minimum_size.y = 52
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	if pixel_font != null:
		label.add_theme_font_override("font", pixel_font)
	label.add_theme_font_size_override("font_size", 20)
	label.add_theme_color_override("font_color", Color(1, 1, 1, 1))

	for button in buttons:
		_style_action_button(button)

	label.remove_theme_stylebox_override("normal")
	label.modulate = Color(1, 1, 1, 1)
	_blink_labels.erase(label)

	var is_hijack := "HIJACK" in label.text or "NEGOTIATING" in label.text

	# Warn on low fuel OR low patience (terminal invert + blink when critical).
	# Hijack rows always invert + blink — crisis is the main signal.
	var fuel := label.text.get_slice("Fuel: ", 1).get_slice("%", 0).to_int()
	var patience := label.text.get_slice("Pat: ", 1).get_slice("%", 0).to_int()
	var warn_level := mini(fuel, patience)
	if is_hijack or warn_level < 20:
		var warn := StyleBoxFlat.new()
		warn.bg_color = Color(1, 1, 1, 1)
		warn.content_margin_left = 10
		warn.content_margin_right = 10
		warn.content_margin_top = 6
		warn.content_margin_bottom = 6
		label.add_theme_stylebox_override("normal", warn)
		label.add_theme_color_override("font_color", Color(0, 0, 0, 1))
	if (is_hijack or warn_level < 10) and label not in _blink_labels:
		_blink_labels.append(label)

	var row_icon := hijack_icon if is_hijack and hijack_icon != null else plane_icon
	var plane := _make_row_icon(row_icon, 32)
	row.add_child(plane)
	row.move_child(plane, 0)


func _style_action_button(button: Button) -> void:
	if pixel_font != null:
		button.add_theme_font_override("font", pixel_font)
	button.add_theme_font_size_override("font_size", 16)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 22)
	button.add_theme_constant_override("h_separation", 6)
	button.add_theme_stylebox_override("normal", _btn_normal)
	button.add_theme_stylebox_override("hover", _btn_hover)
	button.add_theme_stylebox_override("pressed", _btn_pressed)
	button.add_theme_stylebox_override("disabled", _btn_disabled)
	button.add_theme_stylebox_override("focus", _btn_focus)
	button.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	button.add_theme_color_override("font_hover_color", Color(0, 0, 0, 1))
	button.add_theme_color_override("font_pressed_color", Color(0, 0, 0, 1))
	button.add_theme_color_override("font_disabled_color", Color(0.45, 0.45, 0.45, 1))
	button.add_theme_color_override("icon_normal_color", Color(1, 1, 1, 1))
	button.add_theme_color_override("icon_hover_color", Color(0, 0, 0, 1))
	button.add_theme_color_override("icon_pressed_color", Color(0, 0, 0, 1))
	button.add_theme_color_override("icon_disabled_color", Color(0.45, 0.45, 0.45, 1))

	var action := str(button.get_meta("action", ""))
	match action:
		"land":
			button.custom_minimum_size = Vector2(118, 40)
			button.icon = landing_icon
		"hold":
			button.custom_minimum_size = Vector2(118, 40)
			# HOLD uses pause; RESUME uses play so the toggle is obvious.
			if "RESUME" in button.text:
				button.icon = resume_icon
			else:
				button.icon = hold_icon
		"divert":
			button.custom_minimum_size = Vector2(148, 40)
			button.icon = divert_icon
		"negotiate":
			button.custom_minimum_size = Vector2(118, 40)
			button.icon = negotiate_icon
		"emergency":
			button.custom_minimum_size = Vector2(118, 40)
			button.icon = emergency_icon
		_:
			button.custom_minimum_size = Vector2(110, 40)


func _on_blink_tick() -> void:
	_blink_on = not _blink_on
	# filter() returns a plain Array; rebuild a typed Array[Label] instead.
	var kept: Array[Label] = []
	for label in _blink_labels:
		if is_instance_valid(label):
			kept.append(label)
	_blink_labels = kept
	for label in _blink_labels:
		label.modulate.a = 1.0 if _blink_on else 0.25
