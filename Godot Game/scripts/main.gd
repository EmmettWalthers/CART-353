extends Control

## Airport arrival board.
## Each flight tracks fuel + passenger patience.
## Actions: LAND (uses runway), HOLD (save fuel, burn patience), DIVERT (send away).

var planes: Dictionary = {}

var planes_landed = 0
var planes_crashed = 0
var planes_diverted = 0
var plane_ready = false
var runway_busy = false
var planes_waiting = 0

# Odd/even tick so Holding flights only burn fuel every other second.
var _fuel_tick := 0

@onready var planes_crashed_label: Label = $PanelContainer/VBoxContainer/PlanesCrashed
@onready var planes_counter: Label = $PanelContainer/VBoxContainer/PlanesCounter
@onready var planes_diverted_label: Label = $PanelContainer/VBoxContainer/PlanesDiverted
@onready var arrival_timer: Timer = $ArrivalTimer
@onready var fuel_timer: Timer = $FuelTimer
@onready var planes_list: VBoxContainer = $PanelContainer/VBoxContainer/PlanesList
@onready var runway_timer: Timer = $RunwayTimer
@onready var runway_label: Label = $PanelContainer/VBoxContainer/RunwayLabel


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

		planes[plane_number] = {
			"fuel": fuel_amount,
			"patience": patience_amount,
			"status": "Waiting",
		}

		if fuel_timer.is_stopped():
			fuel_timer.start()

		planes_waiting += 1
		update_planes_list()


func _on_fuel_timer_timeout() -> void:
	_fuel_tick += 1
	var crashed_planes: Array = []
	var diverted_planes: Array = []

	for plane in planes:
		var data: Dictionary = planes[plane]
		var holding: bool = data["status"] == "Holding"

		# HOLD tradeoff: fuel drains half as often, patience drains twice as fast.
		var burn_fuel := true
		if holding and (_fuel_tick % 2) == 1:
			burn_fuel = false
		if burn_fuel:
			data["fuel"] -= 1

		var patience_loss := 2 if holding else 1
		# More traffic = passengers get angrier faster.
		if planes_waiting >= 4:
			patience_loss += 1
		if runway_busy:
			patience_loss += 1
		data["patience"] -= patience_loss

		if data["fuel"] <= 0:
			crashed_planes.append(plane)
		elif data["patience"] <= 0:
			# Airline / passengers give up — forced divert, not a crash.
			diverted_planes.append(plane)

	for plane in crashed_planes:
		_remove_plane(plane)
		planes_crashed += 1
		planes_crashed_label.text = "Planes Crashed: " + str(planes_crashed)

	for plane in diverted_planes:
		_remove_plane(plane)
		planes_diverted += 1
		planes_diverted_label.text = "Planes Diverted: " + str(planes_diverted)

	update_planes_list()


func update_planes_list():
	for child in planes_list.get_children():
		child.queue_free()

	for plane in planes:
		var data: Dictionary = planes[plane]
		var hbox = HBoxContainer.new()
		hbox.set_meta("flight_row", true)

		var label = Label.new()
		label.add_theme_font_size_override("font_size", 20)
		label.text = (
			plane
			+ " | Fuel: " + str(data["fuel"]) + "%"
			+ " | Pat: " + str(maxi(data["patience"], 0)) + "%"
			+ " | " + data["status"]
		)

		var hold_button = Button.new()
		hold_button.add_theme_font_size_override("font_size", 16)
		if data["status"] == "Holding":
			hold_button.text = " RESUME "
		else:
			hold_button.text = " HOLD "
		hold_button.pressed.connect(toggle_hold_plane.bind(plane))

		var divert_button = Button.new()
		divert_button.add_theme_font_size_override("font_size", 16)
		divert_button.text = " DIVERT "
		divert_button.pressed.connect(divert_plane.bind(plane))

		var land_button = Button.new()
		land_button.add_theme_font_size_override("font_size", 16)
		land_button.text = " LAND "
		land_button.disabled = runway_busy
		land_button.set_meta("action", "land")
		land_button.pressed.connect(land_plane.bind(plane))

		hold_button.set_meta("action", "hold")
		divert_button.set_meta("action", "divert")

		hbox.add_theme_constant_override("separation", 12)
		hbox.add_child(label)
		hbox.add_child(hold_button)
		hbox.add_child(divert_button)
		hbox.add_child(land_button)
		planes_list.add_child(hbox)


func toggle_hold_plane(plane) -> void:
	if not planes.has(plane):
		return
	if planes[plane]["status"] == "Holding":
		planes[plane]["status"] = "Waiting"
	else:
		planes[plane]["status"] = "Holding"
	update_planes_list()


func divert_plane(plane) -> void:
	if not planes.has(plane):
		return
	_remove_plane(plane)
	planes_diverted += 1
	planes_diverted_label.text = "Planes Diverted: " + str(planes_diverted)
	update_planes_list()


func land_plane(plane):
	if runway_busy:
		return
	if not planes.has(plane):
		return
	_remove_plane(plane)
	planes_landed += 1
	planes_counter.text = "Planes Landed: " + str(planes_landed)
	runway_busy = true
	update_planes_list()
	runway_label.text = "Runway: Occupied"
	runway_timer.start()


func _remove_plane(plane) -> void:
	if planes.has(plane):
		planes.erase(plane)
		planes_waiting = maxi(planes_waiting - 1, 0)


func _on_runway_timer_timeout() -> void:
	runway_busy = false
	runway_label.text = "Runway: Available"
	# Refresh so LAND buttons unlock without waiting for the next fuel tick.
	update_planes_list()
