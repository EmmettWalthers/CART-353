extends Control

## Airport arrival board.
## Each flight tracks fuel + passenger patience.
## Actions: LAND, HOLD, DIVERT — plus rare HIJACK crisis choices.
## A timed shift ends with a letter grade based on score.

var planes: Dictionary = {}

var planes_landed = 0
var planes_crashed = 0
var planes_diverted = 0
var score = 0
var plane_ready = false
var runway_busy = false
var planes_waiting = 0

# Point table.
const SCORE_LAND := 100
const SCORE_LAND_PATIENCE_BONUS := 25
const SCORE_LAND_PATIENCE_THRESHOLD := 50
const SCORE_DIVERT := 10
const SCORE_CRASH := -150
const SCORE_RADIO_SUCCESS := 100
const SCORE_EMERGENCY := 150

# Shift length and letter-grade cutoffs (score after one shift).
const SHIFT_SECONDS := 90
const GRADE_A := 700
const GRADE_B := 450
const GRADE_C := 250
const GRADE_D := 0

# Odd/even tick so Holding flights only burn fuel every other second.
var _fuel_tick := 0

# Hijack: very rare, one at a time. Warm up so it doesn't hit on the first plane.
const HIJACK_CHANCE := 0.05
const HIJACK_TICK_CHANCE := 0.015
const HIJACK_WARMUP_SPAWNS := 3
const HIJACK_SECONDS := 14
const NEGOTIATE_SECONDS := 5.0
const EMERGENCY_RUNWAY_SECONDS := 8.0
const NORMAL_RUNWAY_SECONDS := 3.0
const NEGOTIATE_SUCCESS_CHANCE := 0.6

var spawn_count := 0
var active_hijack_plane := ""
var negotiating := false
var shift_left := SHIFT_SECONDS
var shift_over := false

var _grade_overlay: Control
var _grade_letter: Label
var _grade_summary: Label

@onready var score_label: Label = $PanelContainer/VBoxContainer/ScoreLabel
@onready var shift_label: Label = $PanelContainer/VBoxContainer/ShiftLabel
@onready var planes_crashed_label: Label = $PanelContainer/VBoxContainer/PlanesCrashed
@onready var planes_counter: Label = $PanelContainer/VBoxContainer/PlanesCounter
@onready var planes_diverted_label: Label = $PanelContainer/VBoxContainer/PlanesDiverted
@onready var arrival_timer: Timer = $ArrivalTimer
@onready var fuel_timer: Timer = $FuelTimer
@onready var planes_list: VBoxContainer = $PanelContainer/VBoxContainer/PlanesList
@onready var runway_timer: Timer = $RunwayTimer
@onready var runway_label: Label = $PanelContainer/VBoxContainer/RunwayLabel
@onready var hijack_timer: Timer = $HijackTimer
@onready var negotiate_timer: Timer = $NegotiateTimer
@onready var shift_timer: Timer = $ShiftTimer
@onready var eyebrow: Label = $PanelContainer/VBoxContainer/Header/HeaderText/Eyebrow
@onready var pixel_font: Font = load("res://assets/fonts/LazyFox Pixel Font 1.ttf")


func _ready() -> void:
	_build_grade_overlay()
	_update_shift_label()


func _on_arrival_timer_timeout() -> void:
	if shift_over:
		return
	spawn_plane()
	plane_ready = true
	arrival_timer.start(randf_range(5.0, 10.0))


func spawn_plane():
	if shift_over:
		return
	if planes_waiting < 5:
		var plane_number = "A" + str(randi_range(100, 199))

		while planes.has(plane_number):
			plane_number = "A" + str(randi_range(100, 199))

		var fuel_amount = randi_range(25, 50)
		# Patience starts high; angry passengers are a second fail state beside fuel.
		var patience_amount = randi_range(35, 70)

		var status := "Waiting"
		var hijack_left := 0
		spawn_count += 1
		# Rare hijack on spawn — never while another crisis is already active.
		if (
			active_hijack_plane == ""
			and not negotiating
			and spawn_count > HIJACK_WARMUP_SPAWNS
			and randf() < HIJACK_CHANCE
		):
			status = "HIJACK"
			hijack_left = HIJACK_SECONDS
			active_hijack_plane = plane_number
			if hijack_timer.is_stopped():
				hijack_timer.start()

		planes[plane_number] = {
			"fuel": fuel_amount,
			"patience": patience_amount,
			"status": status,
			"hijack_left": hijack_left,
		}

		if fuel_timer.is_stopped():
			fuel_timer.start()

		planes_waiting += 1
		_update_alert_banner()
		update_planes_list()


func _on_fuel_timer_timeout() -> void:
	if shift_over:
		return
	_fuel_tick += 1
	var crashed_planes: Array = []
	var diverted_planes: Array = []

	for plane in planes:
		var data: Dictionary = planes[plane]
		var holding: bool = data["status"] == "Holding"
		var hijacked: bool = data["status"] == "HIJACK" or data["status"] == "NEGOTIATING"

		# HOLD tradeoff: fuel drains half as often, patience drains twice as fast.
		var burn_fuel := true
		if holding and (_fuel_tick % 2) == 1:
			burn_fuel = false
		if burn_fuel:
			data["fuel"] -= 1

		# During a hijack, passengers are frozen — the crisis timer is the threat.
		if not hijacked:
			var patience_loss := 2 if holding else 1
			# More traffic = passengers get angrier faster.
			if planes_waiting >= 4:
				patience_loss += 1
			if runway_busy:
				patience_loss += 1
			data["patience"] -= patience_loss

		if data["fuel"] <= 0:
			crashed_planes.append(plane)
		elif not hijacked and data["patience"] <= 0:
			# Airline / passengers give up — forced divert, not a crash.
			diverted_planes.append(plane)

	for plane in crashed_planes:
		_register_crash(plane)

	for plane in diverted_planes:
		_register_divert(plane)

	# Tiny mid-session chance so a hijack can appear on an already-waiting flight.
	_maybe_start_random_hijack()

	_update_alert_banner()
	update_planes_list()


func _on_hijack_timer_timeout() -> void:
	if shift_over:
		return
	if active_hijack_plane == "" or negotiating:
		return
	if not planes.has(active_hijack_plane):
		active_hijack_plane = ""
		_update_alert_banner()
		return

	var data: Dictionary = planes[active_hijack_plane]
	data["hijack_left"] = maxi(int(data.get("hijack_left", 0)) - 1, 0)
	if data["hijack_left"] <= 0:
		# Timeout — incident becomes a crash.
		var plane := active_hijack_plane
		_register_crash(plane)
		_update_alert_banner()
		update_planes_list()
		return

	_update_alert_banner()
	update_planes_list()


func _on_negotiate_timer_timeout() -> void:
	if shift_over:
		return
	if active_hijack_plane == "" or not planes.has(active_hijack_plane):
		negotiating = false
		active_hijack_plane = ""
		_update_alert_banner()
		update_planes_list()
		return

	var plane := active_hijack_plane
	negotiating = false
	if randf() < NEGOTIATE_SUCCESS_CHANCE:
		# Talked down — flight returns to normal queue with a patience bump.
		var data: Dictionary = planes[plane]
		data["status"] = "Waiting"
		data["hijack_left"] = 0
		data["patience"] = mini(int(data["patience"]) + 20, 90)
		active_hijack_plane = ""
		hijack_timer.stop()
		_add_score(SCORE_RADIO_SUCCESS)
	else:
		# Negotiation fails — crash.
		_register_crash(plane)

	_update_alert_banner()
	update_planes_list()


func _on_shift_timer_timeout() -> void:
	if shift_over:
		return
	shift_left = maxi(shift_left - 1, 0)
	_update_shift_label()
	if shift_left <= 0:
		_end_shift()


func update_planes_list():
	for child in planes_list.get_children():
		child.queue_free()

	if shift_over:
		return

	for plane in planes:
		var data: Dictionary = planes[plane]
		var hbox = HBoxContainer.new()
		hbox.set_meta("flight_row", true)

		var status_text: String = data["status"]
		if status_text == "HIJACK":
			status_text = "HIJACK T-" + str(int(data.get("hijack_left", 0)))

		var label = Label.new()
		label.add_theme_font_size_override("font_size", 20)
		label.text = (
			plane
			+ " | Fuel: " + str(data["fuel"]) + "%"
			+ " | Pat: " + str(maxi(data["patience"], 0)) + "%"
			+ " | " + status_text
		)

		hbox.add_theme_constant_override("separation", 12)
		hbox.add_child(label)

		if data["status"] == "HIJACK" or data["status"] == "NEGOTIATING":
			_add_hijack_buttons(hbox, plane, data["status"] == "NEGOTIATING")
		else:
			_add_normal_buttons(hbox, plane, data)

		planes_list.add_child(hbox)


func _add_normal_buttons(hbox: HBoxContainer, plane: String, data: Dictionary) -> void:
	var hold_button = Button.new()
	hold_button.add_theme_font_size_override("font_size", 16)
	if data["status"] == "Holding":
		hold_button.text = " RESUME "
	else:
		hold_button.text = " HOLD "
	hold_button.pressed.connect(toggle_hold_plane.bind(plane))
	hold_button.set_meta("action", "hold")

	var divert_button = Button.new()
	divert_button.add_theme_font_size_override("font_size", 16)
	divert_button.text = " DIVERT "
	divert_button.pressed.connect(divert_plane.bind(plane))
	divert_button.set_meta("action", "divert")

	var land_button = Button.new()
	land_button.add_theme_font_size_override("font_size", 16)
	land_button.text = " LAND "
	land_button.disabled = runway_busy
	land_button.set_meta("action", "land")
	land_button.pressed.connect(land_plane.bind(plane))

	hbox.add_child(hold_button)
	hbox.add_child(divert_button)
	hbox.add_child(land_button)


func _add_hijack_buttons(hbox: HBoxContainer, plane: String, is_negotiating: bool) -> void:
	var radio_button = Button.new()
	radio_button.add_theme_font_size_override("font_size", 16)
	radio_button.text = " RADIO "
	radio_button.disabled = is_negotiating
	radio_button.set_meta("action", "negotiate")
	radio_button.pressed.connect(negotiate_hijack.bind(plane))

	var emerg_button = Button.new()
	emerg_button.add_theme_font_size_override("font_size", 16)
	emerg_button.text = " EMERG "
	emerg_button.disabled = is_negotiating or runway_busy
	emerg_button.set_meta("action", "emergency")
	emerg_button.pressed.connect(emergency_land_hijack.bind(plane))

	var divert_button = Button.new()
	divert_button.add_theme_font_size_override("font_size", 16)
	divert_button.text = " DIVERT "
	divert_button.disabled = is_negotiating
	divert_button.set_meta("action", "divert")
	divert_button.pressed.connect(divert_plane.bind(plane))

	hbox.add_child(radio_button)
	hbox.add_child(emerg_button)
	hbox.add_child(divert_button)


func toggle_hold_plane(plane) -> void:
	if shift_over:
		return
	if not planes.has(plane):
		return
	if planes[plane]["status"] == "HIJACK" or planes[plane]["status"] == "NEGOTIATING":
		return
	if planes[plane]["status"] == "Holding":
		planes[plane]["status"] = "Waiting"
	else:
		planes[plane]["status"] = "Holding"
	update_planes_list()


func divert_plane(plane) -> void:
	if shift_over:
		return
	if not planes.has(plane):
		return
	_register_divert(plane)
	_update_alert_banner()
	update_planes_list()


func land_plane(plane):
	if shift_over:
		return
	if runway_busy:
		return
	if not planes.has(plane):
		return
	if planes[plane]["status"] == "HIJACK" or planes[plane]["status"] == "NEGOTIATING":
		return
	var patience_left: int = int(planes[plane]["patience"])
	_remove_plane(plane)
	planes_landed += 1
	planes_counter.text = "Planes Landed: " + str(planes_landed)
	var land_points := SCORE_LAND
	if patience_left >= SCORE_LAND_PATIENCE_THRESHOLD:
		land_points += SCORE_LAND_PATIENCE_BONUS
	_add_score(land_points)
	runway_busy = true
	update_planes_list()
	runway_label.text = "Runway: Occupied"
	runway_timer.start(NORMAL_RUNWAY_SECONDS)


func negotiate_hijack(plane) -> void:
	if shift_over:
		return
	if negotiating:
		return
	if plane != active_hijack_plane or not planes.has(plane):
		return
	if planes[plane]["status"] != "HIJACK":
		return
	negotiating = true
	planes[plane]["status"] = "NEGOTIATING"
	hijack_timer.stop()
	negotiate_timer.start(NEGOTIATE_SECONDS)
	_update_alert_banner()
	update_planes_list()


func emergency_land_hijack(plane) -> void:
	if shift_over:
		return
	if runway_busy:
		return
	if plane != active_hijack_plane or not planes.has(plane):
		return
	_clear_hijack_if(plane)
	_remove_plane(plane)
	planes_landed += 1
	planes_counter.text = "Planes Landed: " + str(planes_landed)
	_add_score(SCORE_EMERGENCY)
	runway_busy = true
	runway_label.text = "Runway: LOCKDOWN"
	# Emergency landing clears the crisis but locks the runway longer for inspection.
	runway_timer.start(EMERGENCY_RUNWAY_SECONDS)
	_update_alert_banner()
	update_planes_list()


func _maybe_start_random_hijack() -> void:
	if shift_over:
		return
	if active_hijack_plane != "" or negotiating:
		return
	if spawn_count <= HIJACK_WARMUP_SPAWNS:
		return
	if randf() >= HIJACK_TICK_CHANCE:
		return

	var candidates: Array = []
	for plane in planes:
		var status: String = planes[plane]["status"]
		if status == "Waiting" or status == "Holding":
			candidates.append(plane)
	if candidates.is_empty():
		return

	var target: String = candidates[randi() % candidates.size()]
	planes[target]["status"] = "HIJACK"
	planes[target]["hijack_left"] = HIJACK_SECONDS
	active_hijack_plane = target
	if hijack_timer.is_stopped():
		hijack_timer.start()


func _add_score(amount: int) -> void:
	score += amount
	score_label.text = "Score: " + str(score)


func _register_crash(plane) -> void:
	_clear_hijack_if(plane)
	_remove_plane(plane)
	planes_crashed += 1
	planes_crashed_label.text = "Planes Crashed: " + str(planes_crashed)
	_add_score(SCORE_CRASH)


func _register_divert(plane) -> void:
	_clear_hijack_if(plane)
	_remove_plane(plane)
	planes_diverted += 1
	planes_diverted_label.text = "Planes Diverted: " + str(planes_diverted)
	_add_score(SCORE_DIVERT)


func _clear_hijack_if(plane) -> void:
	if active_hijack_plane == plane:
		active_hijack_plane = ""
		negotiating = false
		hijack_timer.stop()
		negotiate_timer.stop()


func _update_alert_banner() -> void:
	if shift_over:
		return
	if active_hijack_plane != "" and planes.has(active_hijack_plane):
		var data: Dictionary = planes[active_hijack_plane]
		if data["status"] == "NEGOTIATING":
			eyebrow.text = "!! RADIO LINK " + active_hijack_plane + " — STAND BY"
		else:
			eyebrow.text = (
				"!! HIJACK "
				+ active_hijack_plane
				+ " — RESPOND T-"
				+ str(int(data.get("hijack_left", 0)))
			)
	else:
		eyebrow.text = "AIR TRAFFIC CONTROL"


func _update_shift_label() -> void:
	var minutes := shift_left / 60
	var seconds := shift_left % 60
	shift_label.text = "Shift: %d:%02d" % [minutes, seconds]


func _letter_grade_for_score(final_score: int) -> String:
	if final_score >= GRADE_A:
		return "A"
	if final_score >= GRADE_B:
		return "B"
	if final_score >= GRADE_C:
		return "C"
	if final_score >= GRADE_D:
		return "D"
	return "F"


func _build_grade_overlay() -> void:
	_grade_overlay = Control.new()
	_grade_overlay.name = "GradeOverlay"
	_grade_overlay.visible = false
	_grade_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grade_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_grade_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0, 0, 0, 0.82)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_grade_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grade_overlay.add_child(center)

	var panel := PanelContainer.new()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0, 0, 0, 1)
	panel_style.set_border_width_all(2)
	panel_style.border_color = Color(1, 1, 1, 1)
	panel_style.content_margin_left = 36
	panel_style.content_margin_right = 36
	panel_style.content_margin_top = 28
	panel_style.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "SHIFT COMPLETE"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if pixel_font != null:
		title.add_theme_font_override("font", pixel_font)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	vbox.add_child(title)

	_grade_letter = Label.new()
	_grade_letter.text = "B"
	_grade_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if pixel_font != null:
		_grade_letter.add_theme_font_override("font", pixel_font)
	_grade_letter.add_theme_font_size_override("font_size", 72)
	_grade_letter.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	vbox.add_child(_grade_letter)

	_grade_summary = Label.new()
	_grade_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if pixel_font != null:
		_grade_summary.add_theme_font_override("font", pixel_font)
	_grade_summary.add_theme_font_size_override("font_size", 20)
	_grade_summary.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	vbox.add_child(_grade_summary)

	var restart := Button.new()
	restart.text = " NEW SHIFT "
	if pixel_font != null:
		restart.add_theme_font_override("font", pixel_font)
	restart.add_theme_font_size_override("font_size", 20)
	restart.custom_minimum_size = Vector2(220, 48)
	restart.pressed.connect(_restart_shift)
	vbox.add_child(restart)


func _end_shift() -> void:
	shift_over = true
	shift_left = 0
	_update_shift_label()

	arrival_timer.stop()
	fuel_timer.stop()
	hijack_timer.stop()
	negotiate_timer.stop()
	runway_timer.stop()
	shift_timer.stop()

	active_hijack_plane = ""
	negotiating = false
	planes.clear()
	planes_waiting = 0
	update_planes_list()

	var grade := _letter_grade_for_score(score)
	_grade_letter.text = grade
	_grade_summary.text = (
		"Score: " + str(score)
		+ "\nLanded: " + str(planes_landed)
		+ "  Diverted: " + str(planes_diverted)
		+ "  Crashed: " + str(planes_crashed)
	)
	eyebrow.text = "SHIFT OVER — GRADE " + grade
	_grade_overlay.visible = true
	_grade_overlay.move_to_front()


func _restart_shift() -> void:
	planes.clear()
	planes_landed = 0
	planes_crashed = 0
	planes_diverted = 0
	score = 0
	plane_ready = false
	runway_busy = false
	planes_waiting = 0
	_fuel_tick = 0
	spawn_count = 0
	active_hijack_plane = ""
	negotiating = false
	shift_left = SHIFT_SECONDS
	shift_over = false

	score_label.text = "Score: 0"
	planes_counter.text = "Planes Landed: 0"
	planes_crashed_label.text = "Planes Crashed: 0"
	planes_diverted_label.text = "Planes Diverted: 0"
	runway_label.text = "Runway: Available"
	eyebrow.text = "AIR TRAFFIC CONTROL"
	_update_shift_label()
	update_planes_list()

	_grade_overlay.visible = false
	arrival_timer.start(2.0)
	shift_timer.start()


func _remove_plane(plane) -> void:
	if planes.has(plane):
		planes.erase(plane)
		planes_waiting = maxi(planes_waiting - 1, 0)


func _on_runway_timer_timeout() -> void:
	if shift_over:
		return
	runway_busy = false
	runway_label.text = "Runway: Available"
	# Refresh so LAND / EMERG buttons unlock without waiting for the next fuel tick.
	update_planes_list()
