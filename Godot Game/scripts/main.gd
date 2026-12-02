extends Control

## Airport arrival board.
## Each flight tracks fuel + passenger patience.
## Actions: LAND, HOLD, DIVERT — plus rare HIJACK crisis choices.

var planes: Dictionary = {}

var planes_landed = 0
var planes_crashed = 0
var planes_diverted = 0
var score = 0
var plane_ready = false
var runway_busy = false
var planes_waiting = 0

# Small point table — end-of-shift grade can use this later.
const SCORE_LAND := 100
const SCORE_LAND_PATIENCE_BONUS := 25
const SCORE_LAND_PATIENCE_THRESHOLD := 50
const SCORE_DIVERT := 10
const SCORE_CRASH := -150
const SCORE_RADIO_SUCCESS := 100
const SCORE_EMERGENCY := 150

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

@onready var score_label: Label = $PanelContainer/VBoxContainer/ScoreLabel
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
@onready var eyebrow: Label = $PanelContainer/VBoxContainer/Header/HeaderText/Eyebrow


func _on_arrival_timer_timeout() -> void:
	spawn_plane()
	plane_ready = true
	arrival_timer.start(randf_range(5.0, 10.0))


func spawn_plane():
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


func update_planes_list():
	for child in planes_list.get_children():
		child.queue_free()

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
	if not planes.has(plane):
		return
	_register_divert(plane)
	_update_alert_banner()
	update_planes_list()


func land_plane(plane):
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


func _remove_plane(plane) -> void:
	if planes.has(plane):
		planes.erase(plane)
		planes_waiting = maxi(planes_waiting - 1, 0)


func _on_runway_timer_timeout() -> void:
	runway_busy = false
	runway_label.text = "Runway: Available"
	# Refresh so LAND / EMERG buttons unlock without waiting for the next fuel tick.
	update_planes_list()
