extends Control

enum State {STATE_BACK, STATE_FRONT, STATE_MATCHED}

signal clicked(card_node)
signal music_started(card_node)
signal music_stopped(card_node)
signal pin_toggled(card_node, pinned_state)

var state = State.STATE_BACK
var sound_file: String = ""
var song_id: String = ""
var audio_stream: AudioStream = null
var is_locked: bool = false
var playback_tween: Tween = null
var pin_container: HBoxContainer = null
var active_pins: Dictionary = {} # player_session_id -> TextureRect
var is_pinned: bool = false
var volume_db_offset: float = 0.0
var is_title_card: bool = false
var title_char: String = ""

var left_button_pressed: bool = false
var long_press_timer: SceneTreeTimer = null
var is_long_press_triggered: bool = false
var drag_start_pos: Vector2
var is_dragged: bool = false

# StyleBoxes constructed programmatically for visual customization
var style_back_bg: StyleBoxFlat
var style_back_border: StyleBoxFlat
var style_front_bg: StyleBoxFlat
var style_front_border: StyleBoxFlat
var style_matched_bg: StyleBoxFlat
var style_matched_border: StyleBoxFlat

@onready var panel = %Panel
@onready var border_panel = %BorderPanel
@onready var label = %Label
@onready var music_icon = %MusicIcon
@onready var thumbnail = %Thumbnail
@onready var equalizer = %Equalizer
@onready var audio_player = %AudioPlayer

# Visualizer heights
var bar_targets = [10.0, 10.0, 10.0]
var bar_heights = [10.0, 10.0, 10.0]

func _ready():
	# Card Back Stylebox (Cyber Indigo)
	var style_back = StyleBoxFlat.new()
	style_back.bg_color = Color("#180f2d")
	style_back.border_width_left = 3
	style_back.border_width_top = 3
	style_back.border_width_right = 3
	style_back.border_width_bottom = 3
	style_back.border_color = Color("#9d4edd") # Neon purple border
	style_back.corner_radius_top_left = 12
	style_back.corner_radius_top_right = 12
	style_back.corner_radius_bottom_left = 12
	style_back.corner_radius_bottom_right = 12
	style_back.shadow_color = Color(0, 0, 0, 0.4)
	style_back.shadow_size = 4
	style_back.shadow_offset = Vector2(0, 4)
	style_back.anti_aliasing = false
	
	style_back_bg = style_back.duplicate()
	style_back_bg.border_width_left = 0
	style_back_bg.border_width_top = 0
	style_back_bg.border_width_right = 0
	style_back_bg.border_width_bottom = 0
	
	style_back_border = style_back.duplicate()
	style_back_border.draw_center = false
	style_back_border.shadow_size = 0

	# Card Front Stylebox (Active Cyan Glow)
	var style_front = StyleBoxFlat.new()
	style_front.bg_color = Color("#240046")
	style_front.border_width_left = 3
	style_front.border_width_top = 3
	style_front.border_width_right = 3
	style_front.border_width_bottom = 3
	style_front.border_color = Color("#00f5d4") # Glowing neon teal/cyan
	style_front.corner_radius_top_left = 12
	style_front.corner_radius_top_right = 12
	style_front.corner_radius_bottom_left = 12
	style_front.corner_radius_bottom_right = 12
	style_front.shadow_color = Color(0.0, 0.96, 0.83, 0.35) # Glowing shadow
	style_front.shadow_size = 8
	style_front.shadow_offset = Vector2(0, 0)
	style_front.anti_aliasing = false
	
	style_front_bg = style_front.duplicate()
	style_front_bg.border_width_left = 0
	style_front_bg.border_width_top = 0
	style_front_bg.border_width_right = 0
	style_front_bg.border_width_bottom = 0
	
	style_front_border = style_front.duplicate()
	style_front_border.draw_center = false
	style_front_border.shadow_size = 0

	# Card Matched Stylebox (Muted Emerald)
	var style_matched = StyleBoxFlat.new()
	style_matched.bg_color = Color("#0c2f1d")
	style_matched.border_width_left = 2
	style_matched.border_width_top = 2
	style_matched.border_width_right = 2
	style_matched.border_width_bottom = 2
	style_matched.border_color = Color("#00f5d4").lerp(Color("#52b788"), 0.5) # Glowing Emerald Border
	style_matched.corner_radius_top_left = 12
	style_matched.corner_radius_top_right = 12
	style_matched.corner_radius_bottom_left = 12
	style_matched.corner_radius_bottom_right = 12
	style_matched.shadow_color = Color(0.06, 0.73, 0.51, 0.15)
	style_matched.shadow_size = 3
	style_matched.shadow_offset = Vector2(0, 1)
	style_matched.anti_aliasing = false
	
	style_matched_bg = style_matched.duplicate()
	style_matched_bg.border_width_left = 0
	style_matched_bg.border_width_top = 0
	style_matched_bg.border_width_right = 0
	style_matched_bg.border_width_bottom = 0
	
	style_matched_border = style_matched.duplicate()
	style_matched_border.draw_center = false
	style_matched_border.shadow_size = 0

	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	audio_player.finished.connect(func():
		music_stopped.emit(self)
	)
	
	# Pin container will be dynamically created when set_player_pin is called
		
	update_visuals()
	_update_internal_scales()

func _notification(what):
	if what == NOTIFICATION_RESIZED:
		_update_internal_scales()

func _update_internal_scales():
	pivot_offset = size / 2.0
	if panel and is_inside_tree():
		panel.pivot_offset = panel.size / 2.0
		var scale_factor = clamp(panel.size.x / 160.0, 0.7, 2.2)
		if music_icon:
			music_icon.scale = Vector2.ONE * scale_factor
			music_icon.pivot_offset = music_icon.size / 2.0
		if equalizer:
			equalizer.scale = Vector2.ONE * scale_factor
			equalizer.pivot_offset = Vector2.ZERO
		if thumbnail and thumbnail.material and thumbnail.material is ShaderMaterial:
			var t_size = thumbnail.size if thumbnail.size.x > 0 else panel.size
			thumbnail.material.set_shader_parameter("corner_radius", 12.0)
			thumbnail.material.set_shader_parameter("rect_size", t_size)


func _gui_input(event: InputEvent):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if not is_locked:
				if event.pressed:
					left_button_pressed = true
					is_long_press_triggered = false
					is_dragged = false
					drag_start_pos = event.global_position
					long_press_timer = get_tree().create_timer(0.5)
					_wait_for_long_press(long_press_timer)
				else:
					left_button_pressed = false
					if not is_long_press_triggered and not is_dragged:
						handle_click()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if not is_locked:
				toggle_pin()
				
	elif event is InputEventMouseMotion:
		if left_button_pressed and not is_dragged:
			if event.global_position.distance_to(drag_start_pos) > 10.0:
				is_dragged = true

func _wait_for_long_press(timer: SceneTreeTimer):
	await timer.timeout
	if left_button_pressed and not is_long_press_triggered:
		is_long_press_triggered = true
		toggle_pin()

func handle_click():
	if state == State.STATE_BACK:
		if has_node("/root/SFX"):
			get_node("/root/SFX").play_click()
		clicked.emit(self)
	elif state == State.STATE_FRONT or state == State.STATE_MATCHED:
		if has_node("/root/SFX"):
			get_node("/root/SFX").play_click()
		if audio_player.playing:
			stop_audio()
		else:
			play_audio()

func toggle_pin():
	is_pinned = not is_pinned
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
		
	var my_session_id = "local"
	var my_pin = "📌"
	if OnlineManager.is_multiplayer:
		my_session_id = OnlineManager.my_session_id
		my_pin = OnlineManager.my_pin
		
	set_player_pin(my_session_id, my_pin, is_pinned)
	pin_toggled.emit(self, is_pinned)

func unpin():
	is_pinned = false
	var my_session_id = "local"
	if OnlineManager.is_multiplayer:
		my_session_id = OnlineManager.my_session_id
	set_player_pin(my_session_id, "", false)

func set_player_pin(player_session_id: String, pin_emoji: String, is_pinned_state: bool):
	if not pin_container and panel:
		pin_container = HBoxContainer.new()
		pin_container.alignment = BoxContainer.ALIGNMENT_END
		pin_container.layout_mode = 1
		pin_container.anchors_preset = Control.PRESET_TOP_RIGHT
		pin_container.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		pin_container.offset_left = -100
		pin_container.offset_top = 4
		pin_container.offset_right = -4
		pin_container.offset_bottom = 24
		pin_container.mouse_filter = Control.MOUSE_FILTER_PASS
		panel.add_child(pin_container)
		
	if is_pinned_state:
		var pin_icon: TextureRect
		var icon_path = pin_emoji if pin_emoji.begins_with("res://") else "res://assets/icons/pin.svg"
		if active_pins.has(player_session_id):
			pin_icon = active_pins[player_session_id]
			pin_icon.texture = load(icon_path)
		else:
			pin_icon = TextureRect.new()
			pin_icon.texture = load(icon_path)
			pin_icon.custom_minimum_size = Vector2(25, 25)
			pin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pin_icon.mouse_filter = Control.MOUSE_FILTER_PASS
			pin_container.add_child(pin_icon)
			active_pins[player_session_id] = pin_icon
			
		# Store the pin emoji as metadata for multiplayer state syncing
		pin_icon.set_meta("pin_emoji", pin_emoji)
		
		# Set pin color to white
		pin_icon.modulate = Color(1, 1, 1)
	else:
		if active_pins.has(player_session_id):
			var pin_icon = active_pins[player_session_id]
			pin_container.remove_child(pin_icon)
			pin_icon.queue_free()
			active_pins.erase(player_session_id)
			
	var my_session_id = "local"
	if OnlineManager.is_multiplayer:
		my_session_id = OnlineManager.my_session_id
	if player_session_id == my_session_id:
		is_pinned = is_pinned_state

func clear_all_pins():
	active_pins.clear()
	is_pinned = false
	if pin_container:
		for child in pin_container.get_children():
			child.queue_free()

func update_pin_session_id(old_id: String, new_id: String):
	if active_pins.has(old_id):
		var pin_label = active_pins[old_id]
		active_pins.erase(old_id)
		active_pins[new_id] = pin_label


func update_visuals():
	if not panel:
		return
	
	# Apply transparency and overlays according to state
	modulate.a = 1.0
	
	if is_title_card:
		if state == State.STATE_BACK:
			panel.add_theme_stylebox_override("panel", style_back_bg)
			border_panel.add_theme_stylebox_override("panel", style_back_border)
			label.text = title_char
			label.visible = true
			
			var card_w = custom_minimum_size.x if custom_minimum_size.x > 0 else size.x
			if card_w > 0:
				label.add_theme_font_size_override("font_size", int(card_w * 0.6))
			
			label.add_theme_color_override("font_color", Color("#ffffff"))
			
			music_icon.visible = false
			thumbnail.visible = false
			equalizer.visible = false
		elif state == State.STATE_FRONT:
			panel.add_theme_stylebox_override("panel", style_front_bg)
			border_panel.add_theme_stylebox_override("panel", style_front_border)
			label.visible = false
			music_icon.visible = false
			thumbnail.visible = false
			equalizer.visible = true
		return
	
	if state == State.STATE_BACK:
		panel.add_theme_stylebox_override("panel", style_back_bg)
		border_panel.add_theme_stylebox_override("panel", style_back_border)
			
		label.visible = false
		music_icon.texture = load("res://assets/icons/note.svg")
		music_icon.modulate = Color("#9d4edd")
		music_icon.visible = true
		thumbnail.visible = false
		equalizer.visible = false
	elif state == State.STATE_FRONT:
		panel.add_theme_stylebox_override("panel", style_front_bg)
		border_panel.add_theme_stylebox_override("panel", style_front_border)
			
		label.visible = false
		music_icon.visible = false
		thumbnail.visible = false
		equalizer.visible = true
	elif state == State.STATE_MATCHED:
		panel.add_theme_stylebox_override("panel", style_matched_bg)
		border_panel.add_theme_stylebox_override("panel", style_matched_border)
		
		# Show image thumbnail if it exists, otherwise show default checkmark ✓
		var jpg_path = ""
		if song_id != "":
			jpg_path = "res://assets/sounds/" + song_id + "/" + song_id + ".jpg"
		else:
			var clean_base = sound_file.get_basename()
			var jpg_name = clean_base + ".jpg"
			jpg_path = "res://assets/sounds/" + jpg_name
		
		if ResourceLoader.exists(jpg_path) or FileAccess.file_exists(jpg_path) or FileAccess.file_exists(jpg_path + ".import") or FileAccess.file_exists(jpg_path + ".remap"):
			thumbnail.texture = load(jpg_path)
			thumbnail.visible = true
			label.visible = false
			if not thumbnail.material or not (thumbnail.material is ShaderMaterial):
				var mat = ShaderMaterial.new()
				mat.shader = load("res://rounded_corners.gdshader")
				thumbnail.material = mat
			if thumbnail.material:
				var t_size = thumbnail.size if thumbnail.size.x > 0 else panel.size
				thumbnail.material.set_shader_parameter("corner_radius", 12.0)
				thumbnail.material.set_shader_parameter("rect_size", t_size)
		else:
			thumbnail.visible = false
			label.text = ""
			label.visible = true
			
		music_icon.visible = false
		equalizer.visible = false
		modulate.a = 0.75 # Soft fade for matched cards

func _process(delta):
	# Only run visualizer updates when flipped open and audio is playing
	if state == State.STATE_FRONT and equalizer.visible and audio_player.playing:
		animate_bar(%Bar1, delta, 0)
		animate_bar(%Bar2, delta, 1)
		animate_bar(%Bar3, delta, 2)
	else:
		# Smoothly fade visualizer bars to zero height if not playing
		fade_bar_to_zero(%Bar1, delta, 0)
		fade_bar_to_zero(%Bar2, delta, 1)
		fade_bar_to_zero(%Bar3, delta, 2)

func animate_bar(bar: ColorRect, delta: float, index: int):
	if randf() < 0.12:
		bar_targets[index] = randf_range(10.0, 48.0)
	
	# Smoothly transition heights
	bar_heights[index] = lerp(bar_heights[index], bar_targets[index], 16.0 * delta)
	
	# Resize and position the bar centered vertically
	bar.size.y = bar_heights[index]
	bar.position.y = - bar_heights[index] / 2.0

func fade_bar_to_zero(bar: ColorRect, delta: float, index: int):
	bar_targets[index] = 4.0
	bar_heights[index] = lerp(bar_heights[index], bar_targets[index], 16.0 * delta)
	bar.size.y = bar_heights[index]
	bar.position.y = - bar_heights[index] / 2.0

# State transitions & Animations

func flip_to_front():
	if state != State.STATE_BACK:
		return
	
	is_locked = true
	panel.scale = Vector2.ONE
	var tween = create_tween()
	# Shrink horizontally to 0 to simulate 3D rotate
	tween.tween_property(self, "scale:x", 0.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func():
		state = State.STATE_FRONT
		update_visuals()
		play_audio()
	)
	# Expand back to normal width
	tween.tween_property(self, "scale:x", 1.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func():
		is_locked = false
	)

func flip_to_back():
	if state != State.STATE_FRONT:
		return
	
	is_locked = true
	panel.scale = Vector2.ONE
	var tween = create_tween()
	# Shrink
	tween.tween_property(self, "scale:x", 0.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func():
		state = State.STATE_BACK
		update_visuals()
	)
	# Expand
	tween.tween_property(self, "scale:x", 1.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func():
		is_locked = false
	)

func mark_as_matched():
	is_locked = true
	panel.scale = Vector2.ONE
	clear_all_pins()
	
	# Pop scale visual feedback
	var tween = create_tween()
	tween.tween_property(self, "scale", Vector2(1.15, 1.15), 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func():
		state = State.STATE_MATCHED
		update_visuals()
	)
	tween.tween_property(self, "scale", Vector2(1.0, 1.0), 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func():
		is_locked = false
	)

func shake():
	# Shake animation on error
	var tween = create_tween()
	var start_x = position.x
	
	# Quick shifts left/right
	tween.tween_property(self, "position:x", start_x - 12.0, 0.05)
	tween.tween_property(self, "position:x", start_x + 12.0, 0.05)
	tween.tween_property(self, "position:x", start_x - 8.0, 0.05)
	tween.tween_property(self, "position:x", start_x + 8.0, 0.05)
	tween.tween_property(self, "position:x", start_x, 0.05)

# Audio logic

func play_audio():
	if not audio_stream:
		# Lazy load the resource when card is flipped to optimize memory
		var full_path = ""
		if song_id != "":
			full_path = "res://assets/sounds/" + song_id + "/" + sound_file
		else:
			full_path = "res://assets/sounds/" + sound_file
		audio_stream = load(full_path)
		audio_player.stream = audio_stream
	
	# Stop any currently running playback tween
	if playback_tween and playback_tween.is_valid():
		playback_tween.kill()
	
	audio_player.volume_db = -20.0 + volume_db_offset
	audio_player.play(0.0)
	# print("Playing card sound file from beginning: ", sound_file)
	music_started.emit(self)
	
	# Fade in volume smoothly to 0.0 dB + volume_db_offset
	playback_tween = create_tween()
	playback_tween.tween_property(audio_player, "volume_db", 0.0 + volume_db_offset, 0.25)

func stop_audio():
	# Stop active playback tween
	if playback_tween and playback_tween.is_valid():
		playback_tween.kill()
		
	# Smooth volume fade-out
	var fade_tween = create_tween()
	fade_tween.tween_property(audio_player, "volume_db", -40.0, 0.25)
	fade_tween.tween_callback(func():
		audio_player.stop()
		music_stopped.emit(self)
	)

func is_audio_playing() -> bool:
	return audio_player.playing if audio_player else false
