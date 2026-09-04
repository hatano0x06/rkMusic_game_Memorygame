extends Control

const RESOLUTIONS = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]
const RESOLUTION_NAMES = ["小さい", "ちょい小さい", "普通", "ちょい大きい", "大きい"]

const DIFFICULTY_PAIRS = [4, 5, 6, 7, 8]
const DIFFICULTY_NAMES = ["簡単", "少し簡単", "普通", "少し難しい", "難しい"]

var grid_size: int = 6 # Default 6 pairs (12 cards, Normal difficulty)
var total_pairs: int = 6
var turns_taken: int = 0
var matched_pairs: int = 0
var selected_cards: Array = []
var is_input_locked: bool = false
var _is_victory_pending: bool = false

var song_play_starts: Dictionary = {}
var song_listening_durations: Dictionary = {}
var pinned_card: Control = null
var player_pinned_cards: Dictionary = {}

# Drag scroll variables for CardGridScroll
var is_dragging_grid: bool = false
var drag_start_mouse_pos: Vector2
var drag_start_scroll_pos: Vector2

# Drag scroll variables for ScoreboardScroll
var is_dragging_scoreboard: bool = false
var drag_start_sb_mouse_pos: Vector2
var drag_start_sb_scroll_pos: int = 0

# JSON song database
var game_data: Dictionary = {}

var current_board_cards: Array = []
var reconnect_overlay: ColorRect = null
var active_toast_node: PanelContainer = null

# Global style references for programmatic UI updates
var btn_normal: StyleBoxFlat
var btn_hover: StyleBoxFlat
var btn_pressed: StyleBoxFlat
var btn_active: StyleBoxFlat

#sound sample
var audio_stream: AudioStream = null
@onready var audio_player = %AudioPlayer
var playback_tween: Tween = null
var sample_playback_queue: Array = []
var sample_playback_index: int = -1

# Multiplayer state & UI variables
var is_multiplayer_mode: bool = false
var lobby_players_nodes: Array = []
var scoreboard_labels: Dictionary = {}

# Multiplayer Turn Timer variables
var turn_time_left: float = 0.0
var has_shown_30s_warning: bool = false
var is_timer_active: bool = false

var multiplay_menu_screen: CenterContainer
var lobby_screen: CenterContainer
var multiplay_btn: Button
var room_code_input: LineEdit
var lobby_room_code_label: Label
var lobby_room_code: Label
var lobby_player_count_label: Label
var lobby_start_btn: Button
var lobby_scroll: ScrollContainer
var lobby_player_list: VBoxContainer
var lobby_loading_indicator: VBoxContainer
var lobby_difficulty_slider: HSlider
var lobby_difficulty_value_label: Label
var status_label: Label
var room_list_container: VBoxContainer
var scoreboard_scroll: ScrollContainer = null
var ingame_scoreboard: BoxContainer
var private_room_checkbox: CheckBox
var ingame_volume_slider: HSlider = null


func _ready():
	var custom_font = load("res://assets/NotoSansJP-Bold.ttf")
	if custom_font:
		var app_theme = Theme.new()
		app_theme.default_font = custom_font
		self.theme = app_theme

	# Randomly select a default username and tag from the list
	randomize()
	var selected_user = AUTO_USER_LIST[randi() % AUTO_USER_LIST.size()]
	OnlineManager.my_display_name = selected_user["name"]
	if selected_user["tags"].is_empty():
		OnlineManager.my_pin = DEFAULT_TAG
	else:
		OnlineManager.my_pin = selected_user["tags"][randi() % selected_user["tags"].size()]
		
	setup_theme_styles()
	load_game_data()
	
	# Setup LinkButton base styles
	%LinkButton.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	%LinkButton.add_theme_font_size_override("font_size", 28)
	
	# Setup Resolution Button Options
	%ResolutionBtn.clear()
	for res_name in RESOLUTION_NAMES:
		%ResolutionBtn.add_item(res_name)
	
	# Detect current window size and select the closest option
	var current_size = DisplayServer.window_get_size()
	var is_phone = isSmartPhone()
	var selected_idx = 2 # Default 1920x1080 / 1080x1920 ("普通")
	for i in range(RESOLUTIONS.size()):
		var _target_res = Vector2i(RESOLUTIONS[i].y, RESOLUTIONS[i].x) if is_phone else RESOLUTIONS[i]
		if abs(_target_res.x - current_size.x) < 50 and abs(_target_res.y - current_size.y) < 50:
			selected_idx = i
			break
	%ResolutionBtn.select(selected_idx)
	
	# Apply initial scaling factor based on detected resolution
	var base_height = 1280.0 if is_phone else 720.0
	var target_res = Vector2i(RESOLUTIONS[selected_idx].y, RESOLUTIONS[selected_idx].x) if is_phone else RESOLUTIONS[selected_idx]
	var init_scale_factor = target_res.y / base_height
	get_viewport().content_scale_factor = init_scale_factor
	
	# Connect difficulty slider
	%DifficultySlider.value_changed.connect(_on_difficulty_slider_changed)
	%StartBtn.pressed.connect(start_game)
	%OptionsBtn.pressed.connect(show_options)
	%OptionsBackBtn.pressed.connect(go_to_menu)
	%MenuBtn.pressed.connect(go_to_menu)
	%RestartBtn.pressed.connect(start_game)
	%ShareBtn.pressed.connect(_on_share_btn_pressed)
	%ReplayBtn.pressed.connect(_on_replay_btn_pressed)
	%VictoryMenuBtn.pressed.connect(go_to_menu)
	%DialogCloseBtn.pressed.connect(_on_dialog_close_pressed)
	%MatchDialog.gui_input.connect(_on_match_dialog_gui_input)
	%VolumeSlider.value_changed.connect(_on_volume_changed)
	%VolumeSampleBtn.pressed.connect(_on_volumeSample_btn_pressed)
	# audio_player.finished.connect(_on_sample_audio_finished)
	%ResolutionBtn.item_selected.connect(_on_resolution_selected)
	
	# Connect OnlineManager signals
	OnlineManager.connection_status_changed.connect(_on_connection_status_changed)
	OnlineManager.match_joined.connect(_on_match_joined)
	OnlineManager.player_list_updated.connect(_on_player_list_updated)
	OnlineManager.game_started.connect(_on_online_game_started)
	OnlineManager.card_flipped_received.connect(_on_online_card_flipped)
	OnlineManager.card_match_received.connect(_on_online_card_matched)
	OnlineManager.card_mismatch_received.connect(_on_online_card_mismatched)
	OnlineManager.card_pin_received.connect(_on_online_card_pin)
	OnlineManager.dialog_close_received.connect(_on_online_dialog_closed)
	OnlineManager.match_left.connect(_on_online_match_left)
	OnlineManager.connection_lost.connect(_on_online_connection_lost)
	OnlineManager.reconnected.connect(_on_online_reconnected)
	OnlineManager.turn_changed.connect(_on_online_turn_changed)
	OnlineManager.sync_game_state_received.connect(_on_online_game_state_synced)
	OnlineManager.player_session_id_changed.connect(_on_online_player_session_id_changed)
	OnlineManager.match_rejected.connect(_on_online_match_rejected)
	OnlineManager.lobby_difficulty_updated.connect(_on_lobby_difficulty_updated)
	OnlineManager.lobby_synced.connect(_on_lobby_synced)
	OnlineManager.room_status_changed.connect(_on_online_room_status_changed)
	
	setup_multiplayer_ui()

	# Set initial UI states
	%DifficultySlider.value = DIFFICULTY_PAIRS.find(grid_size)
	%DifficultyValueLabel.text = _get_difficulty_text(DIFFICULTY_PAIRS.find(grid_size))
	go_to_menu()
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	adjust_layout_for_device()
	
	# Corner instruction label and volume slider programmatically wrapped in a MarginContainer to bypass parent layout overrides
	var wrapper = MarginContainer.new()
	wrapper.size_flags_horizontal = Control.SIZE_SHRINK_END
	wrapper.size_flags_vertical = Control.SIZE_SHRINK_END
	wrapper.add_theme_constant_override("margin_right", 20)
	wrapper.add_theme_constant_override("margin_bottom", 15)
	
	var vbox = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	vbox.alignment = BoxContainer.ALIGNMENT_END
	
	# In-game volume slider row
	var vol_hbox = HBoxContainer.new()
	vol_hbox.add_theme_constant_override("separation", 6)
	vol_hbox.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	
	var vol_icon = TextureRect.new()
	vol_icon.texture = load("res://assets/icons/speaker.svg")
	vol_icon.custom_minimum_size = Vector2(16, 16)
	vol_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vol_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vol_icon.modulate = Color("#8b8599")
	
	ingame_volume_slider = HSlider.new()
	ingame_volume_slider.custom_minimum_size = Vector2(200, 20)
	ingame_volume_slider.max_value = 1.0
	ingame_volume_slider.step = 0.05
	ingame_volume_slider.value = %VolumeSlider.value
	ingame_volume_slider.value_changed.connect(_on_volume_changed)
	
	# Bright style for slider bar to contrast against dark background
	var slider_track = StyleBoxFlat.new()
	slider_track.bg_color = Color("#34244d")
	slider_track.border_width_left = 1
	slider_track.border_width_top = 1
	slider_track.border_width_right = 1
	slider_track.border_width_bottom = 1
	slider_track.border_color = Color("#7a52a8")
	slider_track.corner_radius_top_left = 4
	slider_track.corner_radius_top_right = 4
	slider_track.corner_radius_bottom_left = 4
	slider_track.corner_radius_bottom_right = 4
	slider_track.content_margin_top = 4
	slider_track.content_margin_bottom = 4
	
	var slider_fill = StyleBoxFlat.new()
	slider_fill.bg_color = Color("#00f5d4")
	slider_fill.corner_radius_top_left = 4
	slider_fill.corner_radius_bottom_left = 4
	slider_fill.corner_radius_top_right = 4
	slider_fill.corner_radius_bottom_right = 4
	slider_fill.content_margin_top = 4
	slider_fill.content_margin_bottom = 4
	
	var slider_fill_hl = slider_fill.duplicate()
	slider_fill_hl.bg_color = Color("#5effeb")
	
	ingame_volume_slider.add_theme_stylebox_override("slider", slider_track)
	ingame_volume_slider.add_theme_stylebox_override("grabber_area", slider_fill)
	ingame_volume_slider.add_theme_stylebox_override("grabber_area_highlight", slider_fill_hl)
	
	%VolumeSlider.add_theme_stylebox_override("slider", slider_track)
	%VolumeSlider.add_theme_stylebox_override("grabber_area", slider_fill)
	%VolumeSlider.add_theme_stylebox_override("grabber_area_highlight", slider_fill_hl)
	
	vol_hbox.add_child(vol_icon)
	vol_hbox.add_child(ingame_volume_slider)
	
	var instruction_label = Label.new()
	instruction_label.text = "右クリック / 長押しで目印"
	instruction_label.add_theme_font_size_override("font_size", 12)
	instruction_label.add_theme_color_override("font_color", Color("#8b8599"))
	instruction_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	
	vbox.add_child(vol_hbox)
	vbox.add_child(instruction_label)
	wrapper.add_child(vbox)
	%GameScreen.add_child(wrapper)
	
	setup_title_cards()

func setup_theme_styles():
	# Background style
	var bg_style = StyleBoxFlat.new()
	bg_style.bg_color = Color("#090317") # Extremely deep dark purple
	%Background.add_theme_stylebox_override("panel", bg_style)
	
	# Stats panels
	var stats_style = StyleBoxFlat.new()
	stats_style.bg_color = Color("#17092e")
	stats_style.border_width_left = 2
	stats_style.border_width_top = 2
	stats_style.border_width_right = 2
	stats_style.border_width_bottom = 2
	stats_style.border_color = Color("#7b2cbf") # Bright purple
	stats_style.corner_radius_top_left = 8
	stats_style.corner_radius_top_right = 8
	stats_style.corner_radius_bottom_left = 8
	stats_style.corner_radius_bottom_right = 8
	%TurnsPanel.add_theme_stylebox_override("panel", stats_style)
	%PairsPanel.add_theme_stylebox_override("panel", stats_style)
	
	# Victory Panel
	var victory_style = StyleBoxFlat.new()
	victory_style.bg_color = Color("#1d083c")
	victory_style.border_width_left = 3
	victory_style.border_width_top = 3
	victory_style.border_width_right = 3
	victory_style.border_width_bottom = 3
	victory_style.border_color = Color("#00f5d4") # Neon teal/cyan
	victory_style.corner_radius_top_left = 16
	victory_style.corner_radius_top_right = 16
	victory_style.corner_radius_bottom_left = 16
	victory_style.corner_radius_bottom_right = 16
	victory_style.shadow_color = Color(0.0, 0.96, 0.83, 0.25)
	victory_style.shadow_size = 15
	
	# Add content margins (padding) to keep content inside the rounded corners by 16px
	victory_style.content_margin_left = 16
	victory_style.content_margin_right = 16
	victory_style.content_margin_top = 16
	victory_style.content_margin_bottom = 16
	
	%VictoryPanel.add_theme_stylebox_override("panel", victory_style)

	# Dialog Panel
	var dialog_style = StyleBoxFlat.new()
	dialog_style.bg_color = Color("#1d083c")
	dialog_style.border_width_left = 3
	dialog_style.border_width_top = 3
	dialog_style.border_width_right = 3
	dialog_style.border_width_bottom = 3
	dialog_style.border_color = Color("#00f5d4")
	dialog_style.corner_radius_top_left = 16
	dialog_style.corner_radius_top_right = 16
	dialog_style.corner_radius_bottom_left = 16
	dialog_style.corner_radius_bottom_right = 16
	dialog_style.shadow_color = Color(0.0, 0.96, 0.83, 0.25)
	dialog_style.shadow_size = 15
	
	# Add content margins (padding) to keep content inside the rounded corners
	dialog_style.content_margin_left = 24
	dialog_style.content_margin_right = 24
	dialog_style.content_margin_top = 16
	dialog_style.content_margin_bottom = 24
	
	# Create a specific style for MatchDialog's DialogPanel to let the image fit tightly
	var match_dialog_style = dialog_style.duplicate()
	match_dialog_style.content_margin_left = 3
	match_dialog_style.content_margin_right = 3
	match_dialog_style.content_margin_top = 3
	match_dialog_style.content_margin_bottom = 0
	
	%DialogPanel.add_theme_stylebox_override("panel", match_dialog_style)
	%OptionsPanel.add_theme_stylebox_override("panel", dialog_style)

	# Buttons styles
	btn_normal = StyleBoxFlat.new()
	btn_normal.bg_color = Color("#1d083c")
	btn_normal.border_width_left = 2
	btn_normal.border_width_top = 2
	btn_normal.border_width_right = 2
	btn_normal.border_width_bottom = 2
	btn_normal.border_color = Color("#9d4edd")
	btn_normal.corner_radius_top_left = 8
	btn_normal.corner_radius_top_right = 8
	btn_normal.corner_radius_bottom_left = 8
	btn_normal.corner_radius_bottom_right = 8
	
	btn_hover = StyleBoxFlat.new()
	btn_hover.bg_color = Color("#320a60")
	btn_hover.border_width_left = 2
	btn_hover.border_width_top = 2
	btn_hover.border_width_right = 2
	btn_hover.border_width_bottom = 2
	btn_hover.border_color = Color("#00f5d4")
	btn_hover.corner_radius_top_left = 8
	btn_hover.corner_radius_top_right = 8
	btn_hover.corner_radius_bottom_left = 8
	btn_hover.corner_radius_bottom_right = 8
	btn_hover.shadow_color = Color(0.0, 0.96, 0.83, 0.12)
	btn_hover.shadow_size = 6
	
	btn_pressed = StyleBoxFlat.new()
	btn_pressed.bg_color = Color("#120024")
	btn_pressed.border_width_left = 2
	btn_pressed.border_width_top = 2
	btn_pressed.border_width_right = 2
	btn_pressed.border_width_bottom = 2
	btn_pressed.border_color = Color("#00f5d4")
	btn_pressed.corner_radius_top_left = 8
	btn_pressed.corner_radius_top_right = 8
	btn_pressed.corner_radius_bottom_left = 8
	btn_pressed.corner_radius_bottom_right = 8

	btn_active = StyleBoxFlat.new()
	btn_active.bg_color = Color("#3c096c")
	btn_active.border_width_left = 2
	btn_active.border_width_top = 2
	btn_active.border_width_right = 2
	btn_active.border_width_bottom = 2
	btn_active.border_color = Color("#00f5d4")
	btn_active.corner_radius_top_left = 8
	btn_active.corner_radius_top_right = 8
	btn_active.corner_radius_bottom_left = 8
	btn_active.corner_radius_bottom_right = 8
	btn_active.shadow_color = Color(0.0, 0.96, 0.83, 0.2)
	btn_active.shadow_size = 8

	var buttons = [
		%StartBtn,
		%MenuBtn, %ShareBtn, %RestartBtn, %ReplayBtn, %VictoryMenuBtn,
		%DialogCloseBtn, %OptionsBtn, %OptionsBackBtn,
		%ResolutionBtn
	]
	if %VolumeSampleBtn:
		buttons.append(%VolumeSampleBtn)
	
	for btn in buttons:
		btn.add_theme_stylebox_override("normal", btn_normal)
		btn.add_theme_stylebox_override("hover", btn_hover)
		btn.add_theme_stylebox_override("pressed", btn_pressed)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	if self.theme:
		self.theme.set_stylebox("normal", "Button", btn_normal)
		self.theme.set_stylebox("hover", "Button", btn_hover)
		self.theme.set_stylebox("pressed", "Button", btn_pressed)
		self.theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())

func _get_difficulty_text(slider_val: int) -> String:
	var _pairs = DIFFICULTY_PAIRS[slider_val]
	var _name = DIFFICULTY_NAMES[slider_val]
	return "%s %d枚" % [_name, _pairs * 2]

func _on_difficulty_slider_changed(value: float):
	var idx = int(value)
	grid_size = DIFFICULTY_PAIRS[idx]
	%DifficultyValueLabel.text = _get_difficulty_text(idx)
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()

func _on_volume_changed(value: float):
	var bus_idx = AudioServer.get_bus_index("Master")
	if bus_idx != -1:
		if value <= 0.0:
			AudioServer.set_bus_mute(bus_idx, true)
		else:
			AudioServer.set_bus_mute(bus_idx, false)
			# Convert linear amplitude to decibel scaling: dB = 20 * log10(val)
			var db = 20.0 * log(value) / log(10.0)
			AudioServer.set_bus_volume_db(bus_idx, db)
	
	# Sync values between Options volume slider and in-game volume slider
	if %VolumeSlider.value != value:
		%VolumeSlider.value = value
	if ingame_volume_slider and ingame_volume_slider.value != value:
		ingame_volume_slider.value = value

func _on_resolution_selected(index: int):
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
		
	if index >= 0 and index < RESOLUTIONS.size():
		var is_phone = isSmartPhone()
		var base_res = RESOLUTIONS[index]
		var target_size = Vector2i(base_res.y, base_res.x) if is_phone else base_res
		DisplayServer.window_set_size(target_size)
		
		# Apply content scale factor (mobile is 1280 base height, PC is 720 base height)
		var base_height = 1280.0 if is_phone else 720.0
		var scale_factor = target_size.y / base_height
		get_viewport().content_scale_factor = scale_factor
		
		# Center the window on screen
		var screen = DisplayServer.window_get_current_screen()
		var screen_size = DisplayServer.screen_get_size(screen)
		var new_pos = (screen_size - target_size) / 2
		new_pos.x = max(0, new_pos.x)
		new_pos.y = max(0, new_pos.y)
		DisplayServer.window_set_position(new_pos)


func _on_volumeSample_btn_pressed():
	var valid_songs = get_valid_songs()
	if valid_songs.is_empty():
		print("No valid songs found for sample playback.")
		return
		
	var random_song = valid_songs.pick_random()
	var song_id = random_song["song_id"]
	var cut_data = random_song["cuts"].pick_random()
	var sound_file = cut_data if cut_data is String else cut_data.get("file", "")
	var volume_db_offset = 0.0 if cut_data is String else cut_data.get("volume_db_offset", 0.0)
	
	# Lazy load the resource
	var full_path = ""
	if song_id != "":
		full_path = "res://assets/sounds/" + song_id + "/" + sound_file
	else:
		full_path = "res://assets/sounds/" + sound_file
		
	audio_stream = load(full_path)
	if audio_stream:
		audio_player.stream = audio_stream
		
		# Stop any currently running playback tween
		if playback_tween and playback_tween.is_valid():
			playback_tween.kill()
		
		audio_player.volume_db = -20.0 + volume_db_offset
		audio_player.play(0.0)
		
		# Fade in volume smoothly to 0.0 dB + volume_db_offset
		playback_tween = create_tween()
		playback_tween.tween_property(audio_player, "volume_db", 0.0 + volume_db_offset, 0.25)

# func _on_volumeSample_btn_pressed2():
# 	if sample_playback_index >= 0:
# 		# If already playing, stop the playback sequence
# 		if audio_player and audio_player.playing:
# 			audio_player.stop()
# 		sample_playback_queue.clear()
# 		sample_playback_index = -1
# 		print("Stopped sample playback queue.")
# 		return
	
# 	var soundTargetList = ["09Eyy4EKeCQ", "fRZz3SbVJCM", "brEkKunWV_w", "EyJNc5V8x3U", "ajk1-WYk_Ls", "_pxvP0JNPDg", "g3BOD2J45Mk", "QQxkfmQJEso", "bMQKpgtRUyw", "5jgzaHQKReg", "ttwOBxEhSwk"];
# 	sample_playback_queue = []
# 	for i in range(soundTargetList.size()):
# 		var soundlist2 = _get_all_audio_files_in_dir("res://assets/sounds/%s" % soundTargetList[i]);
# 		for j in range(soundlist2.size()):
# 			sample_playback_queue.append(soundlist2[j])

# 	sample_playback_queue.sort() # Alphabetical sort
# 	if sample_playback_queue.is_empty():
# 		print("No sound files found in res://assets/sounds/")
# 		return
# 	sample_playback_index = 0
# 	_play_next_sample()

# func _play_next_sample():
# 	if sample_playback_index < 0 or sample_playback_index >= sample_playback_queue.size():
# 		sample_playback_queue.clear()
# 		sample_playback_index = -1
# 		print("Finished playing all volume samples.")
# 		return

# 	var full_path = sample_playback_queue[sample_playback_index]
# 	print(full_path)
# 	print("Playing sample (", sample_playback_index + 1, "/", sample_playback_queue.size(), "): ", full_path.get_file())
	
# 	var volume_db_offset = 0.0
# 	var path_parts = full_path.split("/")
# 	if path_parts.size() >= 2:
# 		var song_id = path_parts[path_parts.size() - 2]
# 		var file_name = path_parts[path_parts.size() - 1]
# 		if game_data.has(song_id):
# 			var song_entry = game_data[song_id]
# 			var cutlist = song_entry.get("cutlist", [])
# 			for cut_data in cutlist:
# 				if cut_data is Dictionary and cut_data.get("file", "") == file_name:
# 					volume_db_offset = cut_data.get("volume_db_offset", 0.0)
# 					break
# 				elif cut_data is String and cut_data == file_name:
# 					break

# 	audio_stream = load(full_path)
# 	if audio_stream:
# 		audio_player.stream = audio_stream
		
# 		# Stop any currently running playback tween
# 		if playback_tween and playback_tween.is_valid():
# 			playback_tween.kill()
		
# 		audio_player.volume_db = -20.0 + volume_db_offset
# 		audio_player.play(0.0)
		
# 		# Fade in volume smoothly to 0.0 dB + volume_db_offset
# 		playback_tween = create_tween()
# 		playback_tween.tween_property(audio_player, "volume_db", 0.0 + volume_db_offset, 0.25)

# func _on_sample_audio_finished():
# 	if sample_playback_index >= 0:
# 		sample_playback_index += 1
# 		_play_next_sample()

# func _get_all_audio_files_in_dir(path: String) -> Array:
# 	var files = []
# 	var dir = DirAccess.open(path)
# 	if dir:
# 		dir.list_dir_begin()
# 		var name = dir.get_next()
# 		while name != "":
# 			if dir.current_is_dir():
# 				if name != "." and name != "..":
# 					files.append_array(_get_all_audio_files_in_dir(path + "/" + name))
# 			else:
# 				var lower_name = name.to_lower()
# 				if lower_name.ends_with(".mp3") or lower_name.ends_with(".wav") or lower_name.ends_with(".ogg"):
# 					files.append(path + "/" + name)
# 				elif lower_name.ends_with(".mp3.import") or lower_name.ends_with(".wav.import") or lower_name.ends_with(".ogg.import"):
# 					var original_path = (path + "/" + name).replace(".import", "")
# 					if not files.has(original_path):
# 						files.append(original_path)
# 			name = dir.get_next()
# 		dir.list_dir_end()
# 	return files


# Core game flow
func go_to_menu():
	if OnlineManager.is_multiplayer:
		OnlineManager.leave_current_match()
		
	is_multiplayer_mode = false
	
	# Stop sample audio
	if audio_player and audio_player.playing:
		audio_player.stop()
	sample_playback_queue.clear()
	sample_playback_index = -1
	
	# Stop card sounds
	for child in %CardGrid.get_children():
		if child.has_method("stop_audio"):
			child.stop_audio()
			
	# Stop and flip back title cards
	var title_container = %MenuScreen.find_child("TitleCardContainer", true, false)
	if title_container:
		for child in _get_all_title_cards(title_container):
			if child.has_method("stop_audio"):
				child.stop_audio()
			if child.state == child.State.STATE_FRONT:
				child.flip_to_back()
			
	%MenuScreen.visible = true
	%GameScreen.visible = false
	%VictoryScreen.visible = false
	%MatchDialog.visible = false
	%OptionsScreen.visible = false
	if multiplay_menu_screen:
		multiplay_menu_screen.visible = false
	if lobby_screen:
		lobby_screen.visible = false
		
	_is_victory_pending = false
	is_input_locked = false
	adjust_layout_for_device()

func start_game():
	is_multiplayer_mode = false
	
	# Stop title cards
	var title_container = %MenuScreen.find_child("TitleCardContainer", true, false)
	if title_container:
		for child in _get_all_title_cards(title_container):
			if child.has_method("stop_audio"):
				child.stop_audio()
	
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
		
	%MenuScreen.visible = false
	%GameScreen.visible = true
	%VictoryScreen.visible = false
	%MatchDialog.visible = false
	%OptionsScreen.visible = false
	_is_victory_pending = false
	
	selected_cards.clear()
	matched_pairs = 0
	turns_taken = 0
	is_input_locked = false
	
	song_play_starts.clear()
	song_listening_durations.clear()
	pinned_card = null
	player_pinned_cards.clear()
	
	total_pairs = grid_size
	
	%TurnsPanel.visible = true
	%RestartBtn.visible = true
	_update_stats_labels_text()
	
	if scoreboard_scroll:
		scoreboard_scroll.visible = false
	if ingame_scoreboard:
		ingame_scoreboard.visible = false
	adjust_layout_for_device()
	
	var valid_songs = get_valid_songs()
	if valid_songs.is_empty():
		push_error("No valid songs with at least 2 cuts found in game_data.json and assets/sounds/!")
		return
		
	# Group available songs by artist to maximize artist diversity (unique artists)
	var artist_to_songs = {}
	for song_info in valid_songs:
		var song_id = song_info["song_id"]
		var artist = game_data.get(song_id, {}).get("artist", "Unknown")
		artist = artist.replace("真・えんま", "焔魔るり")
		if not artist_to_songs.has(artist):
			artist_to_songs[artist] = []
		artist_to_songs[artist].append(song_info)

	# Shuffle lists for random song selection per artist
	for artist in artist_to_songs:
		artist_to_songs[artist].shuffle()
		
	# Round-robin selection of songs from different artists
	var game_songs = []
	var artists = artist_to_songs.keys()
	artists.shuffle()
	
	var artist_indices = {}
	for artist in artists:
		artist_indices[artist] = 0
		
	var has_more_songs = true
	while game_songs.size() < total_pairs and has_more_songs:
		has_more_songs = false
		for artist in artists:
			var idx = artist_indices[artist]
			var songs_list = artist_to_songs[artist]
			if idx < songs_list.size():
				game_songs.append(songs_list[idx])
				artist_indices[artist] = idx + 1
				has_more_songs = true
				if game_songs.size() == total_pairs:
					break
					
	# Recycle songs if the total unique songs count is less than total_pairs
	if game_songs.size() < total_pairs:
		var base_songs = game_songs.duplicate()
		while game_songs.size() < total_pairs:
			var shuffled_copies = base_songs.duplicate()
			shuffled_copies.shuffle()
			game_songs.append_array(shuffled_copies)
		game_songs = game_songs.slice(0, total_pairs)
		
	# Select 2 different cuts for each pair
	var board_cards = []
	for song_info in game_songs:
		var cuts = song_info["cuts"].duplicate()
		cuts.shuffle()
		var cut_A = cuts[0]
		var cut_B = cuts[1]
		
		var file_A = cut_A if cut_A is String else cut_A.get("file", "")
		var offset_A = 0.0 if cut_A is String else cut_A.get("volume_db_offset", 0.0)
		
		var file_B = cut_B if cut_B is String else cut_B.get("file", "")
		var offset_B = 0.0 if cut_B is String else cut_B.get("volume_db_offset", 0.0)
		
		board_cards.append({
			"song_id": song_info["song_id"],
			"sound_file": file_A,
			"volume_db_offset": offset_A
		})
		board_cards.append({
			"song_id": song_info["song_id"],
			"sound_file": file_B,
			"volume_db_offset": offset_B
		})
		
	# Shuffle final board layout
	board_cards.shuffle()
	
	create_board_cards(board_cards)

func create_board_cards(board_cards: Array):
	current_board_cards = board_cards
	# Clear card grid
	for child in %CardGrid.get_children():
		%CardGrid.remove_child(child)
		child.queue_free()
		
	%CardGrid.columns = get_grid_columns()
	
	# Spawn Cards
	var card_scene = load("res://card.tscn")
	for card_data in board_cards:
		var card = card_scene.instantiate()
		card.song_id = card_data["song_id"]
		card.sound_file = card_data["sound_file"]
		card.volume_db_offset = card_data.get("volume_db_offset", 0.0)
		card.clicked.connect(_on_card_clicked)
		card.music_started.connect(_on_card_music_started)
		card.music_stopped.connect(_on_card_music_stopped)
		card.pin_toggled.connect(_on_card_pin_toggled)
		card.custom_minimum_size = Vector2.ZERO
		%CardGrid.add_child(card)

	update_aspect_ratio()


func show_options():
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
		
	# Stop title cards
	var title_container = %MenuScreen.find_child("TitleCardContainer", true, false)
	if title_container:
		for child in _get_all_title_cards(title_container):
			if child.has_method("stop_audio"):
				child.stop_audio()
					
	%MenuScreen.visible = false
	%GameScreen.visible = false
	%VictoryScreen.visible = false
	%MatchDialog.visible = false
	%OptionsScreen.visible = true
	adjust_layout_for_device()

func _on_card_clicked(card_node):
	if is_input_locked or card_node in selected_cards:
		return
		
	# Multiplayer Turn Check
	if is_multiplayer_mode and not OnlineManager.is_my_turn():
		return # Not my turn
		
	_flip_back_mismatched_cards()
	card_node.flip_to_front()
	selected_cards.append(card_node)
	
	if is_multiplayer_mode:
		OnlineManager.send_card_flip(card_node.get_index())
	
	if selected_cards.size() == 2:
		if not is_multiplayer_mode:
			turns_taken += 1
			_update_stats_labels_text()
		
		var first = selected_cards[0]
		var second = selected_cards[1]
		
		# Lock input immediately and wait for flip animation and audio to start
		is_input_locked = true
		await get_tree().create_timer(0.3).timeout
		
		if first.song_id != "" and first.song_id == second.song_id:
			# MATCH SUCCESS
			if is_multiplayer_mode:
				OnlineManager.send_card_match(first.get_index(), second.get_index(), first.song_id)
				_handle_card_match(first.get_index(), second.get_index(), first.song_id)
			else:
				matched_pairs += 1
				_update_stats_labels_text()
				_execute_match_success(first, second)
		else:
			# MISMATCH FAILURE
			if is_multiplayer_mode:
				OnlineManager.send_card_mismatch(first.get_index(), second.get_index())
				_handle_card_mismatch(first.get_index(), second.get_index())
			else:
				_execute_match_failure(first, second)

func _execute_match_success(first, second):
	first.mark_as_matched()
	second.mark_as_matched()
	selected_cards.clear()
	
	# Unpin matched cards
	first.unpin()
	second.unpin()
	if pinned_card == first or pinned_card == second:
		pinned_card = null
		
	# Clear these cards from player_pinned_cards for all players
	for pid in player_pinned_cards.keys():
		if player_pinned_cards[pid] == first or player_pinned_cards[pid] == second:
			player_pinned_cards.erase(pid)
		
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_match()
		
	# Check if JPG exists and show dialog
	var song_id = first.song_id
	var jpg_path = "res://assets/sounds/" + song_id + "/" + song_id + ".jpg"
	
	if ResourceLoader.exists(jpg_path) or FileAccess.file_exists(jpg_path) or FileAccess.file_exists(jpg_path + ".import") or FileAccess.file_exists(jpg_path + ".remap"):
		show_match_dialog(song_id, matched_pairs == total_pairs)
	else:
		if matched_pairs == total_pairs:
			is_input_locked = true
			await get_tree().create_timer(1.0).timeout
			show_victory()
		else:
			if is_multiplayer_mode:
				is_input_locked = not OnlineManager.is_my_turn()
				reset_turn_timer()
			else:
				is_input_locked = false

func _execute_match_failure(first, second):
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_mismatch()
		
	first.shake()
	second.shake()
	
	selected_cards.clear()
	if is_multiplayer_mode:
		OnlineManager.next_turn()
		is_input_locked = not OnlineManager.is_my_turn()
	else:
		is_input_locked = false

func _flip_back_mismatched_cards():
	for child in %CardGrid.get_children():
		if child.state == child.State.STATE_FRONT and not child in selected_cards:
			child.flip_to_back()

func _handle_card_match(first_idx: int, second_idx: int, _song_id: String):
	is_input_locked = true
	var first = %CardGrid.get_child(first_idx)
	var second = %CardGrid.get_child(second_idx)
	# Wait slightly for synchronization/animation flow
	await get_tree().create_timer(0.3).timeout
	matched_pairs += 1
	_update_stats_labels_text()
	_execute_match_success(first, second)

func _handle_card_mismatch(first_idx: int, second_idx: int):
	is_input_locked = true
	var first = %CardGrid.get_child(first_idx)
	var second = %CardGrid.get_child(second_idx)
	await get_tree().create_timer(0.3).timeout
	_execute_match_failure(first, second)


func show_match_dialog(song_id: String, is_final: bool):
	is_input_locked = true
	_is_victory_pending = is_final
	stop_turn_timer()
	
	# Try to get song information from game_data.json
	var song_info = game_data.get(song_id, {})
	var has_link = false
	if not song_info.is_empty():
		var title = song_info.get("title", "")
		var artist = song_info.get("artist", "")
		%LinkButton.text = title
		%DialogArtistLabel.text = "by %s" % artist
		%DialogArtistLabel.visible = true
		
		var link = song_info.get("link", "")
		if not link.is_empty():
			has_link = true
	else:
		# Fallback if JSON does not contain this song
		%LinkButton.text = song_id
		%DialogArtistLabel.text = ""
		%DialogArtistLabel.visible = false

	# Style LinkButton and set URI based on link availability
	if has_link:
		%LinkButton.uri = song_info.get("link", "")
		%LinkButton.underline = LinkButton.UNDERLINE_MODE_ALWAYS
		%LinkButton.add_theme_font_size_override("font_size", 28)
		%LinkButton.add_theme_color_override("font_color", Color("#00f5d4"))
		%LinkButton.add_theme_color_override("font_hover_color", Color("#ffffff"))
	else:
		%LinkButton.uri = ""
		%LinkButton.underline = LinkButton.UNDERLINE_MODE_NEVER
		%LinkButton.add_theme_font_size_override("font_size", 28)
		%LinkButton.add_theme_color_override("font_color", Color("#ffffff"))
		%LinkButton.add_theme_color_override("font_hover_color", Color("#ffffff"))
	
	# Load image
	var img_path = "res://assets/sounds/" + song_id + "/" + song_id + ".jpg"
	%DialogImage.texture = load(img_path)
	
	%MatchDialog.visible = true
	
	# Ensure ShaderMaterial is assigned and update parameters dynamically
	if not %DialogImage.material or not (%DialogImage.material is ShaderMaterial):
		var mat = ShaderMaterial.new()
		mat.shader = load("res://rounded_corners.gdshader")
		%DialogImage.material = mat
		
	await get_tree().process_frame
	if %DialogImage.material:
		%DialogImage.material.set_shader_parameter("corner_radius", 16.0)
		%DialogImage.material.set_shader_parameter("rect_size", %DialogImage.size)

func load_game_data():
	var file_path = "res://assets/game_data.json"
	if FileAccess.file_exists(file_path):
		var file = FileAccess.open(file_path, FileAccess.READ)
		if file:
			var json_text = file.get_as_text()
			file.close()
			var parsed = JSON.parse_string(json_text)
			if parsed is Dictionary:
				game_data = parsed
				print("Successfully loaded game_data.json. Total entries: ", game_data.size())
			else:
				push_error("Failed to parse game_data.json as Dictionary.")
		else:
			push_error("Failed to open game_data.json.")
	else:
		push_error("game_data.json does not exist at: " + file_path)

func _unhandled_input(event: InputEvent):
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if %MatchDialog.visible:
			_on_dialog_close_pressed()
			get_viewport().set_input_as_handled()

func _on_match_dialog_gui_input(event: InputEvent):
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		var local_pos = %DialogPanel.get_local_mouse_position()
		var panel_rect = Rect2(Vector2.ZERO, %DialogPanel.size)
		if not panel_rect.has_point(local_pos):
			_on_dialog_close_pressed()

func _on_dialog_close_pressed():
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
		
	if is_multiplayer_mode:
		if OnlineManager.is_my_turn():
			OnlineManager.send_dialog_close()
			_execute_dialog_close()
	else:
		_execute_dialog_close()

func _execute_dialog_close():
	# Stop card sounds when dialog is closed
	for child in %CardGrid.get_children():
		if child.has_method("stop_audio"):
			child.stop_audio()
			
	%MatchDialog.visible = false
	%DialogImage.texture = null # Free memory from the dialog
	
	if _is_victory_pending:
		show_victory()
	else:
		if is_multiplayer_mode:
			is_input_locked = not OnlineManager.is_my_turn()
			reset_turn_timer()
		else:
			is_input_locked = false


func show_victory():
	%VictoryScreen.visible = true
	adjust_layout_for_device()
	if is_multiplayer_mode:
		OnlineManager.turn_order.clear()
		stop_turn_timer()
	
	# Finalize any ongoing playback durations
	var now = Time.get_ticks_msec()
	for card in song_play_starts.keys():
		var elapsed_ms = now - song_play_starts[card]
		var elapsed_sec = elapsed_ms / 1000.0
		var song_id = card.song_id
		if song_id != "":
			if not song_listening_durations.has(song_id):
				song_listening_durations[song_id] = 0.0
			song_listening_durations[song_id] += elapsed_sec
	song_play_starts.clear()
	
	# Find song with max duration
	var max_duration = 0.0
	var longest_song_id = ""
	for song_id in song_listening_durations:
		var duration = song_listening_durations[song_id]
		if duration > max_duration:
			max_duration = duration
			longest_song_id = song_id
			
	var sub_title_text = ""
	var left_stats_text = ""
	var right_stats_text = ""
	var right_label_text = ""
	var has_victory_link = false
	var victory_link_uri = ""
	var show_song_info = false
	
	# Determine durations representation
	var duration_text = ""
	if max_duration > 0.0:
		var _duration_min = int(max_duration / 60)
		var _duration_sec = int(max_duration) % 60
		if _duration_min > 0:
			duration_text = "%d分%d秒" % [_duration_min, _duration_sec]
		else:
			duration_text = "%d秒" % _duration_sec
	
	if is_multiplayer_mode:
		sub_title_text = "ゲーム終了！"
		left_stats_text = "【最終順位】\n\n"
		
		# Sort players by score
		var ranking = []
		for pid in OnlineManager.players:
			ranking.append({
				"pid": pid,
				"name": OnlineManager.players[pid]["name"],
				"score": OnlineManager.scores.get(pid, 0)
			})
		ranking.sort_custom(func(a, b): return a["score"] > b["score"])
		
		for i in range(ranking.size()):
			var is_me_rank = (ranking[i].get("pid", "") == OnlineManager.my_session_id)
			var display_name = ranking[i]["name"] + " (You)" if is_me_rank else ranking[i]["name"]
			left_stats_text += "%d位: %s (%dペア)\n" % [i + 1, display_name, ranking[i]["score"]]
		
		# Enable Split Layout components
		%LeftPanel.visible = true
		%VSeparator.visible = true
		%RightPanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		%VictoryImage.custom_minimum_size = Vector2(150, 150) # マルチ時はコンパクトに
		
		if longest_song_id != "":
			show_song_info = true
	else:
		sub_title_text = "%dターン でゲームクリア！ " % turns_taken
		
		# Disable Split Layout (only show centered right panel)
		%LeftPanel.visible = false
		%VSeparator.visible = false
		%RightPanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		%VictoryImage.custom_minimum_size = Vector2(220, 220) # シングル時は大きく表示
		
		if longest_song_id != "":
			show_song_info = true

	# Populate Right Panel (Song Details)
	var victory_artist_text = ""
	if show_song_info:
		var song_info = game_data.get(longest_song_id, {})
		if not song_info.is_empty():
			var title = song_info.get("title", "Unknown")
			var artist = song_info.get("artist", "Unknown")
			
			right_stats_text = title
			victory_artist_text = "by %s" % artist
			right_label_text = "最も長く聴いた曲(%s)" % duration_text
			# Load image of the most listened song
			var img_path = "res://assets/sounds/" + longest_song_id + "/" + longest_song_id + ".jpg"
			if ResourceLoader.exists(img_path):
				%VictoryImage.texture = load(img_path)
				%VictoryImage.visible = true
			else:
				%VictoryImage.visible = false
			
			# Get YouTube Link
			var link = song_info.get("link", "")
			if not link.is_empty():
				victory_link_uri = link
				has_victory_link = true
		else:
			%VictoryImage.visible = false
			right_stats_text = ""
	else:
		%VictoryImage.visible = false
		right_stats_text = ""

	# Set texts
	%VictorySubTitle.text = sub_title_text
	%VictoryStats.text = left_stats_text
	%VictoryStatsSong.text = right_stats_text
	%VictorySongLabel.text = right_label_text
	%VictorySongLabel.visible = show_song_info
	%VictoryArtistLabel.text = victory_artist_text
	%VictoryArtistLabel.visible = show_song_info

	# Configure VictoryStatsSong LinkButton styling
	if has_victory_link:
		%VictoryStatsSong.uri = victory_link_uri
		%VictoryStatsSong.underline = LinkButton.UNDERLINE_MODE_ALWAYS
		%VictoryStatsSong.add_theme_color_override("font_color", Color("#00f5d4"))
		%VictoryStatsSong.add_theme_color_override("font_hover_color", Color("#ffffff"))
	else:
		%VictoryStatsSong.uri = ""
		%VictoryStatsSong.underline = LinkButton.UNDERLINE_MODE_NEVER
		%VictoryStatsSong.add_theme_color_override("font_color", Color("#ffffff"))
		%VictoryStatsSong.add_theme_color_override("font_hover_color", Color("#ffffff"))
		
	# Apply rounded corner shader to VictoryImage dynamically
	if %VictoryImage.visible:
		if not %VictoryImage.material or not (%VictoryImage.material is ShaderMaterial):
			var mat = ShaderMaterial.new()
			mat.shader = load("res://rounded_corners.gdshader")
			%VictoryImage.material = mat
			
		await get_tree().process_frame
		if %VictoryImage.material:
			%VictoryImage.material.set_shader_parameter("corner_radius", 16.0)
			%VictoryImage.material.set_shader_parameter("rect_size", %VictoryImage.size)
	
	if is_multiplayer_mode:
		if OnlineManager.is_host:
			%ReplayBtn.text = "もう一度遊ぶ"
		else:
			%ReplayBtn.text = "ロビーに戻る"
	else:
		%ReplayBtn.text = "もう一度遊ぶ"

	
	# Programmatic Collapsible Accordion for songs in the game
	var victory_vbox = %VictoryScreen.get_node("ScrollContainer/Center/VBox")
	if victory_vbox:
		var old_accordion = %VictoryScreen.find_child("AccordionContainer", true, false)
		if old_accordion:
			old_accordion.get_parent().remove_child(old_accordion)
			old_accordion.queue_free()
			
		var accordion_container = VBoxContainer.new()
		accordion_container.name = "AccordionContainer"
		accordion_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		accordion_container.add_theme_constant_override("separation", 10)
		
		var accordion_btn = Button.new()
		accordion_btn.text = "ゲームで使われた楽曲一覧 ▼"
		accordion_btn.custom_minimum_size = Vector2(250, 40)
		accordion_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		accordion_btn.add_theme_font_size_override("font_size", 14)
		accordion_btn.add_theme_stylebox_override("normal", btn_normal)
		accordion_btn.add_theme_stylebox_override("hover", btn_hover)
		accordion_btn.add_theme_stylebox_override("pressed", btn_pressed)
		accordion_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		
		# List panel with background styling
		var panel_style = StyleBoxFlat.new()
		panel_style.bg_color = Color("#17092e") # matching TurnsPanel/PairsPanel
		panel_style.border_width_left = 2
		panel_style.border_width_top = 2
		panel_style.border_width_right = 2
		panel_style.border_width_bottom = 2
		panel_style.border_color = Color("#7b2cbf") # Bright purple
		panel_style.corner_radius_top_left = 8
		panel_style.corner_radius_top_right = 8
		panel_style.corner_radius_bottom_left = 8
		panel_style.corner_radius_bottom_right = 8
		
		var list_panel = PanelContainer.new()
		list_panel.add_theme_stylebox_override("panel", panel_style)
		list_panel.custom_minimum_size = Vector2(0, 160)
		list_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list_panel.visible = false
		
		var scroll = ScrollContainer.new()
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		list_panel.add_child(scroll)
		
		# Add margins inside the scroll list
		var margin_container = MarginContainer.new()
		margin_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		margin_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
		margin_container.add_theme_constant_override("margin_left", 12)
		margin_container.add_theme_constant_override("margin_top", 10)
		margin_container.add_theme_constant_override("margin_right", 12)
		margin_container.add_theme_constant_override("margin_bottom", 10)
		scroll.add_child(margin_container)
		
		var songs_vbox = VBoxContainer.new()
		songs_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		songs_vbox.add_theme_constant_override("separation", 8)
		margin_container.add_child(songs_vbox)
		
		# Gather unique song IDs from the board
		var unique_board_song_ids = []
		for child in %CardGrid.get_children():
			if child.has_method("is_audio_playing") and child.song_id != "" and not unique_board_song_ids.has(child.song_id):
				unique_board_song_ids.append(child.song_id)
				
		for song_id in unique_board_song_ids:
			var song_info = game_data.get(song_id, {})
			if not song_info.is_empty():
				var hbox = HBoxContainer.new()
				hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				
				var title_label = Label.new()
				var s_title = song_info.get("title", "")
				var s_artist = song_info.get("artist", "")
				title_label.text = "•  %s - %s" % [s_title, s_artist]
				title_label.add_theme_font_size_override("font_size", 14)
				title_label.add_theme_color_override("font_color", Color("#ffffff"))
				title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				title_label.clip_text = true
				hbox.add_child(title_label)
				
				var link = song_info.get("link", "")
				if not link.is_empty():
					var ytb_btn = LinkButton.new()
					ytb_btn.text = "YouTube ↗"
					ytb_btn.uri = link
					ytb_btn.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
					ytb_btn.add_theme_color_override("font_color", Color("#00f5d4"))
					ytb_btn.add_theme_color_override("font_hover_color", Color("#ffffff"))
					ytb_btn.add_theme_font_size_override("font_size", 13)
					ytb_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
					hbox.add_child(ytb_btn)
					
				songs_vbox.add_child(hbox)
				
		accordion_container.add_child(accordion_btn)
		accordion_container.add_child(list_panel)
		
		# Connect button toggle event
		accordion_btn.pressed.connect(func():
			if has_node("/root/SFX"):
				get_node("/root/SFX").play_click()
			list_panel.visible = not list_panel.visible
			if list_panel.visible:
				accordion_btn.text = "ゲームで使われた楽曲一覧 ▲"
			else:
				accordion_btn.text = "ゲームで使われた楽曲一覧 ▼"
		)
		
		victory_vbox.add_child(accordion_container)
		victory_vbox.move_child(accordion_container, 1) # Insert between stats and buttons
		
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_win()

func get_valid_songs() -> Array:
	var valid_songs = []
	for song_id in game_data:
		var song_entry = game_data[song_id]
		var cutlist = song_entry.get("cutlist", [])
		if cutlist.size() < 2:
			continue
		
		# Check if the folder exists
		var dir_path = "res://assets/sounds/" + song_id
		if not DirAccess.dir_exists_absolute(dir_path):
			continue
			
		# Check how many cuts in cutlist actually exist on disk
		var existing_cuts = []
		for cut_data in cutlist:
			var cut_name = cut_data if cut_data is String else cut_data.get("file", "")
			var file_path = dir_path + "/" + cut_name
			if ResourceLoader.exists(file_path) or FileAccess.file_exists(file_path) or FileAccess.file_exists(file_path + ".import") or FileAccess.file_exists(file_path + ".remap"):
				existing_cuts.append(cut_data)
		
		if existing_cuts.size() >= 2:
			# Store both the song_id and the list of existing cuts for this song
			valid_songs.append({
				"song_id": song_id,
				"cuts": existing_cuts
			})
	return valid_songs

func _on_card_music_started(playing_card):
	# Record start time for this card
	song_play_starts[playing_card] = Time.get_ticks_msec()
	
	for child in %CardGrid.get_children():
		if child != playing_card and child.has_method("stop_audio"):
			child.stop_audio()

func _on_card_music_stopped(playing_card):
	if song_play_starts.has(playing_card):
		var elapsed_ms = Time.get_ticks_msec() - song_play_starts[playing_card]
		var elapsed_sec = elapsed_ms / 1000.0
		var song_id = playing_card.song_id
		if song_id != "":
			if not song_listening_durations.has(song_id):
				song_listening_durations[song_id] = 0.0
			song_listening_durations[song_id] += elapsed_sec
		song_play_starts.erase(playing_card)
		
	# Only flip back mismatched cards when all card music has fully stopped
	if not _is_any_card_playing_music():
		_flip_back_mismatched_cards()

func _is_any_card_playing_music() -> bool:
	for child in %CardGrid.get_children():
		if child.has_method("is_audio_playing") and child.is_audio_playing():
			return true
	return false

func _on_card_pin_toggled(card_node, is_pinned_state):
	if is_pinned_state:
		if pinned_card and pinned_card != card_node:
			pinned_card.unpin()
		pinned_card = card_node
	else:
		if pinned_card == card_node:
			pinned_card = null

	if is_multiplayer_mode:
		OnlineManager.send_card_pin(card_node.get_index(), OnlineManager.my_pin, is_pinned_state)


# ==========================================
# MULTIPLAYER SYSTEM & UI
# ==========================================

const DEFAULT_TAG = "res://assets/icons/pin.svg"
const MULTIPLAY_PINS = [
	"res://assets/icons/pin.svg",
	"res://assets/icons/dog1.svg",
	"res://assets/icons/dog2.svg",
	"res://assets/icons/speaker.svg",
	"res://assets/icons/bee.svg",
	"res://assets/icons/fish.svg",
	"res://assets/icons/eggplant.svg",
	"res://assets/icons/wolf.svg",
	"res://assets/icons/bat.svg",
	"res://assets/icons/planet.svg",
	"res://assets/icons/antenna.svg",
	"res://assets/icons/moon.svg",
	"res://assets/icons/butterfly.svg",
	"res://assets/icons/tornado.svg",
	"res://assets/icons/camera.svg",
	"res://assets/icons/owl.svg",
	"res://assets/icons/wine.svg",
	"res://assets/icons/bird.svg",
	"res://assets/icons/snake.svg",
	"res://assets/icons/sheep.svg",
	"res://assets/icons/deer.svg",
	"res://assets/icons/leg.svg",
	"res://assets/icons/arm.svg"
]
const MULTIPLAY_PIN_NAMES = [
	"keep", "dog1", "dog2", "speaker", "bee", "fish", "eggplant", "wolf", "bat", "planet", "antenna", "moon", "butterfly", "tornado", "camera", "owl", "wine", "bird", "snake", "sheep", "deer", "leg", "arm"
]

const AUTO_USER_LIST = [
	{"name": "KMNHZ", "tags": ["res://assets/icons/dog1.svg", "res://assets/icons/dog2.svg"]},
	{"name": "とと民", "tags": ["res://assets/icons/fish.svg"]},
	{"name": "ﾅｽﾆｲﾉﾘｵﾝ", "tags": ["res://assets/icons/eggplant.svg"]},
	{"name": "BEES", "tags": ["res://assets/icons/bee.svg"]},
	{"name": "BELLS", "tags": ["res://assets/icons/speaker.svg"]},
	{"name": "なぎんこ", "tags": ["res://assets/icons/wolf.svg"]},

	{"name": "CULUMY", "tags": ["res://assets/icons/bat.svg"]},
	{"name": "先駆者", "tags": ["res://assets/icons/planet.svg"]},
	{"name": "nonet", "tags": ["res://assets/icons/antenna.svg"]},

	{"name": "ヨノーツ", "tags": ["res://assets/icons/moon.svg"]},
	{"name": "SENSES", "tags": []},
	{"name": "aXIs", "tags": ["res://assets/icons/butterfly.svg"]},

	{"name": "フィグナー", "tags": ["res://assets/icons/tornado.svg"]},
	{"name": "被写隊", "tags": ["res://assets/icons/camera.svg"]},
	{"name": "刻命者", "tags": ["res://assets/icons/owl.svg"]},

	{"name": "uwo_ter", "tags": ["res://assets/icons/wine.svg"]},

	{"name": "Deαr", "tags": ["res://assets/icons/bird.svg"]},
	{"name": "宝蛇連", "tags": ["res://assets/icons/snake.svg"]},

	{"name": "HOMIE", "tags": ["res://assets/icons/sheep.svg", "res://assets/icons/deer.svg"]},
	{"name": "LIMBS", "tags": ["res://assets/icons/leg.svg", "res://assets/icons/arm.svg"]}
]

func setup_multiplayer_ui():
	# Add Multiplayer button on MenuScreen
	multiplay_btn = Button.new()
	multiplay_btn.text = "みんなで遊ぶ"
	multiplay_btn.custom_minimum_size = Vector2(200, 50)
	multiplay_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	multiplay_btn.add_theme_font_size_override("font_size", 18)
	multiplay_btn.add_theme_stylebox_override("normal", btn_normal)
	multiplay_btn.add_theme_stylebox_override("hover", btn_hover)
	multiplay_btn.add_theme_stylebox_override("pressed", btn_pressed)
	multiplay_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	
	# Explicitly set text colors to ensure visibility
	multiplay_btn.add_theme_color_override("font_color", Color("#ffffff"))
	multiplay_btn.add_theme_color_override("font_hover_color", Color("#00f5d4"))
	multiplay_btn.add_theme_color_override("font_pressed_color", Color("#ffffff"))
	
	var menu_vbox = %MenuScreen.get_node("VBox")
	if menu_vbox:
		# Create Spacer for the "隙間" between "ひとりで遊ぶ" and "みんなで遊ぶ"
		var button_spacer = Control.new()
		button_spacer.name = "ButtonSpacer"
		button_spacer.custom_minimum_size = Vector2(0, 10)
		menu_vbox.add_child(button_spacer)
		
		menu_vbox.add_child(multiplay_btn)
		
		# Move just below Play Game button
		var start_btn = %StartBtn
		if start_btn:
			var start_idx = start_btn.get_index()
			menu_vbox.move_child(button_spacer, start_idx + 1)
			menu_vbox.move_child(multiplay_btn, start_idx + 2)
	
	multiplay_btn.pressed.connect(_on_multiplay_btn_pressed)

	
	# Create MultiplayMenuScreen
	multiplay_menu_screen = CenterContainer.new()
	multiplay_menu_screen.name = "MultiplayMenuScreen"
	multiplay_menu_screen.layout_mode = 1
	multiplay_menu_screen.anchors_preset = Control.PRESET_FULL_RECT
	multiplay_menu_screen.visible = false
	add_child(multiplay_menu_screen)

	var mp_panel = PanelContainer.new()
	var mp_style = StyleBoxFlat.new()
	mp_style.bg_color = Color("#1d083c")
	mp_style.border_width_left = 3
	mp_style.border_width_top = 3
	mp_style.border_width_right = 3
	mp_style.border_width_bottom = 3
	mp_style.border_color = Color("#00f5d4")
	mp_style.corner_radius_top_left = 16
	mp_style.corner_radius_top_right = 16
	mp_style.corner_radius_bottom_left = 16
	mp_style.corner_radius_bottom_right = 16
	mp_style.content_margin_left = 24
	mp_style.content_margin_right = 24
	mp_style.content_margin_top = 16
	mp_style.content_margin_bottom = 24

	mp_panel.add_theme_stylebox_override("panel", mp_style)
	multiplay_menu_screen.add_child(mp_panel)
	
	var mp_vbox = VBoxContainer.new()
	mp_vbox.custom_minimum_size = Vector2(360, 0)
	mp_vbox.add_theme_constant_override("separation", 15)
	mp_panel.add_child(mp_vbox)
	
	# Title
	var mp_title = Label.new()
	mp_title.text = "みんなで遊ぶ"
	mp_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mp_title.add_theme_color_override("font_color", Color("#00f5d4"))
	mp_title.add_theme_font_size_override("font_size", 28)
	mp_vbox.add_child(mp_title)
	
	# Status label for connection status
	status_label = Label.new()
	status_label.text = ""
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.add_theme_font_size_override("font_size", 12)
	status_label.add_theme_color_override("font_color", Color("#8b8599"))
	mp_vbox.add_child(status_label)
	
	# Create Room Button
	var create_room_btn = Button.new()
	create_room_btn.text = "部屋を公開で作成"
	create_room_btn.custom_minimum_size = Vector2(250, 45)
	create_room_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	create_room_btn.add_theme_stylebox_override("normal", btn_normal)
	create_room_btn.add_theme_stylebox_override("hover", btn_hover)
	create_room_btn.add_theme_stylebox_override("pressed", btn_pressed)
	create_room_btn.pressed.connect(func(): _on_create_room_pressed(false))
	mp_vbox.add_child(create_room_btn)
	
	# Private checkbox
	var create_private_room_btn = Button.new()
	create_private_room_btn.text = "部屋を非公開で作成"
	create_private_room_btn.custom_minimum_size = Vector2(250, 45)
	create_private_room_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	create_private_room_btn.add_theme_stylebox_override("normal", btn_normal)
	create_private_room_btn.add_theme_stylebox_override("hover", btn_hover)
	create_private_room_btn.add_theme_stylebox_override("pressed", btn_pressed)
	create_private_room_btn.pressed.connect(func(): _on_create_room_pressed(true))
	mp_vbox.add_child(create_private_room_btn)

	# Separator
	var sep1 = HSeparator.new()
	mp_vbox.add_child(sep1)
	
	# Join Room Section
	var join_label = Label.new()
	join_label.text = "部屋を検索 / コード入力で参加"
	join_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	join_label.add_theme_font_size_override("font_size", 14)
	mp_vbox.add_child(join_label)
	
	var code_hbox = HBoxContainer.new()
	code_hbox.add_theme_constant_override("separation", 10)
	mp_vbox.add_child(code_hbox)
	
	room_code_input = LineEdit.new()
	room_code_input.placeholder_text = "4桁のコードを入力"
	room_code_input.max_length = 4
	room_code_input.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	room_code_input.alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_code_input.custom_minimum_size = Vector2(0, 35)
	var input_style = StyleBoxFlat.new()
	input_style.bg_color = Color("#090317")
	input_style.border_width_left = 1
	input_style.border_width_top = 1
	input_style.border_width_right = 1
	input_style.border_width_bottom = 1
	input_style.border_color = Color("#9d4edd")
	input_style.corner_radius_top_left = 4
	input_style.corner_radius_top_right = 4
	input_style.corner_radius_bottom_left = 4
	input_style.corner_radius_bottom_right = 4
	room_code_input.add_theme_stylebox_override("normal", input_style)
	code_hbox.add_child(room_code_input)
	
	var join_btn = Button.new()
	join_btn.text = "参加"
	join_btn.custom_minimum_size = Vector2(80, 35)
	join_btn.add_theme_stylebox_override("normal", btn_normal)
	join_btn.add_theme_stylebox_override("hover", btn_hover)
	join_btn.add_theme_stylebox_override("pressed", btn_pressed)
	join_btn.pressed.connect(_on_join_room_pressed)
	code_hbox.add_child(join_btn)
	
	# Search Rooms / Room List Panel
	var search_rooms_btn = Button.new()
	search_rooms_btn.text = "公開中の部屋を検索"
	search_rooms_btn.custom_minimum_size = Vector2(200, 35)
	search_rooms_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	search_rooms_btn.add_theme_stylebox_override("normal", btn_normal)
	search_rooms_btn.add_theme_stylebox_override("hover", btn_hover)
	search_rooms_btn.add_theme_stylebox_override("pressed", btn_pressed)
	search_rooms_btn.pressed.connect(_on_search_rooms_pressed)
	mp_vbox.add_child(search_rooms_btn)
	
	# Scroll for room search results
	var room_scroll = ScrollContainer.new()
	room_scroll.custom_minimum_size = Vector2(0, 100)
	mp_vbox.add_child(room_scroll)
	
	room_list_container = VBoxContainer.new()
	room_list_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_scroll.add_child(room_list_container)
	
	# Back Button
	var mp_back_btn = Button.new()
	mp_back_btn.text = "戻る"
	mp_back_btn.custom_minimum_size = Vector2(160, 40)
	mp_back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mp_back_btn.add_theme_stylebox_override("normal", btn_normal)
	mp_back_btn.add_theme_stylebox_override("hover", btn_hover)
	mp_back_btn.add_theme_stylebox_override("pressed", btn_pressed)
	mp_back_btn.pressed.connect(go_to_menu)
	mp_vbox.add_child(mp_back_btn)
	
	# Create LobbyScreen
	lobby_screen = CenterContainer.new()
	lobby_screen.name = "LobbyScreen"
	lobby_screen.layout_mode = 1
	lobby_screen.anchors_preset = Control.PRESET_FULL_RECT
	lobby_screen.visible = false
	add_child(lobby_screen)
	
	var lb_panel = PanelContainer.new()
	lb_panel.add_theme_stylebox_override("panel", mp_style)
	lobby_screen.add_child(lb_panel)
	
	var lb_vbox = VBoxContainer.new()
	lb_vbox.custom_minimum_size = Vector2(380, 0)
	lb_vbox.add_theme_constant_override("separation", 15)
	lb_panel.add_child(lb_vbox)
	
	var lb_title = Label.new()
	lb_title.text = "マッチング部屋"
	lb_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb_title.add_theme_color_override("font_color", Color("#00f5d4"))
	lb_title.add_theme_font_size_override("font_size", 28)
	lb_vbox.add_child(lb_title)

	# Room code display (clean non-selectable Label)
	var code_disp_hbox = HBoxContainer.new()
	code_disp_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	code_disp_hbox.add_theme_constant_override("separation", 8)
	lb_vbox.add_child(code_disp_hbox)

	lobby_room_code_label = Label.new()
	lobby_room_code_label.text = "ルームコード: "
	lobby_room_code_label.add_theme_font_size_override("font_size", 14)
	lobby_room_code_label.add_theme_color_override("font_color", Color("#a09cb0"))
	code_disp_hbox.add_child(lobby_room_code_label)

	var code_panel = PanelContainer.new()
	var code_style = StyleBoxFlat.new()
	code_style.bg_color = Color("#1e1035")
	code_style.border_width_left = 2
	code_style.border_width_top = 2
	code_style.border_width_right = 2
	code_style.border_width_bottom = 2
	code_style.border_color = Color("#00f5d4")
	code_style.corner_radius_top_left = 6
	code_style.corner_radius_top_right = 6
	code_style.corner_radius_bottom_left = 6
	code_style.corner_radius_bottom_right = 6
	code_style.content_margin_left = 14
	code_style.content_margin_right = 14
	code_style.content_margin_top = 4
	code_style.content_margin_bottom = 4
	code_panel.add_theme_stylebox_override("panel", code_style)

	lobby_room_code = Label.new()
	lobby_room_code.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lobby_room_code.text = OnlineManager.room_code
	lobby_room_code.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_room_code.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lobby_room_code.add_theme_font_size_override("font_size", 20)
	lobby_room_code.add_theme_color_override("font_color", Color("#00f5d4"))
	code_panel.add_child(lobby_room_code)
	code_disp_hbox.add_child(code_panel)
	
	# Difficulty slider container
	var diff_container = VBoxContainer.new()
	diff_container.name = "LobbyDifficultyContainer"
	diff_container.add_theme_constant_override("separation", 3)
	lb_vbox.add_child(diff_container)

	var diff_lbl = Label.new()
	diff_lbl.text = "難易度"
	diff_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	diff_lbl.add_theme_font_size_override("font_size", 12)
	diff_container.add_child(diff_lbl)
	
	lobby_difficulty_value_label = Label.new()
	lobby_difficulty_value_label.text = "普通 (16枚 / 8ペア)"
	lobby_difficulty_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_difficulty_value_label.add_theme_color_override("font_color", Color("#00f5d4"))
	lobby_difficulty_value_label.add_theme_font_size_override("font_size", 14)
	diff_container.add_child(lobby_difficulty_value_label)
	
	lobby_difficulty_slider = HSlider.new()
	lobby_difficulty_slider.custom_minimum_size = Vector2(250, 30)
	lobby_difficulty_slider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	lobby_difficulty_slider.max_value = 4.0
	lobby_difficulty_slider.value = 2.0
	lobby_difficulty_slider.tick_count = 5
	lobby_difficulty_slider.ticks_on_borders = true
	lobby_difficulty_slider.value_changed.connect(_on_lobby_difficulty_slider_changed)
	diff_container.add_child(lobby_difficulty_slider)


	lobby_player_count_label = Label.new()
	lobby_player_count_label.text = "人数: 0 / 6"
	lobby_player_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_player_count_label.add_theme_font_size_override("font_size", 12)
	lb_vbox.add_child(lobby_player_count_label)
	
	# Loading indicator while syncing player data upon room entry
	lobby_loading_indicator = VBoxContainer.new()
	lobby_loading_indicator.alignment = BoxContainer.ALIGNMENT_CENTER
	lobby_loading_indicator.custom_minimum_size = Vector2(0, 24)
	lobby_loading_indicator.visible = false
	lb_vbox.add_child(lobby_loading_indicator)
	
	var loading_lbl = Label.new()
	loading_lbl.name = "LoadingLabel"
	loading_lbl.text = "プレイヤー情報を同期中..."
	loading_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	loading_lbl.add_theme_font_size_override("font_size", 12)
	loading_lbl.add_theme_color_override("font_color", Color("#00f5d4"))
	lobby_loading_indicator.add_child(loading_lbl)

	# Player list scroll
	lobby_scroll = ScrollContainer.new()
	lobby_scroll.custom_minimum_size = Vector2(0, 200)
	lb_vbox.add_child(lobby_scroll)
	
	lobby_player_list = VBoxContainer.new()
	lobby_player_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lobby_scroll.add_child(lobby_player_list)
			
	# Buttons
	var lb_btn_hbox = HBoxContainer.new()
	lb_btn_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	lb_btn_hbox.add_theme_constant_override("separation", 20)
	lb_vbox.add_child(lb_btn_hbox)
	
	var leave_btn = Button.new()
	leave_btn.text = "退室"
	leave_btn.custom_minimum_size = Vector2(130, 45)
	leave_btn.add_theme_stylebox_override("normal", btn_normal)
	leave_btn.add_theme_stylebox_override("hover", btn_hover)
	leave_btn.add_theme_stylebox_override("pressed", btn_pressed)
	leave_btn.pressed.connect(_on_lobby_leave_pressed)
	lb_btn_hbox.add_child(leave_btn)
	
	lobby_start_btn = Button.new()
	lobby_start_btn.text = "ゲーム開始"
	lobby_start_btn.custom_minimum_size = Vector2(130, 45)
	lobby_start_btn.add_theme_stylebox_override("normal", btn_normal)
	lobby_start_btn.add_theme_stylebox_override("hover", btn_hover)
	lobby_start_btn.add_theme_stylebox_override("pressed", btn_pressed)
	lobby_start_btn.pressed.connect(_on_lobby_start_pressed)
	lb_btn_hbox.add_child(lobby_start_btn)
	
	# Setup ingame scoreboard on the left side of the grid
	var vbox = %GameScreen.get_node("VBox")
	var grid_wrapper = %GameScreen.get_node("VBox/GridWrapper")
	if vbox and grid_wrapper:
		var game_content_hbox = BoxContainer.new()
		game_content_hbox.name = "GameContentHBox"
		game_content_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		game_content_hbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		game_content_hbox.add_theme_constant_override("separation", 20)
		
		# Insert game_content_hbox in VBox where grid_wrapper was
		vbox.add_child(game_content_hbox)
		vbox.move_child(game_content_hbox, grid_wrapper.get_index())
		
		# Reparent grid_wrapper to game_content_hbox (using reparent() to preserve owners/unique names)
		grid_wrapper.reparent(game_content_hbox)
		grid_wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		# Create scoreboard ScrollContainer to wrap BoxContainer
		scoreboard_scroll = ScrollContainer.new()
		scoreboard_scroll.name = "ScoreboardScroll"
		scoreboard_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		scoreboard_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		
		# Create scoreboard as BoxContainer (can toggle vertical orientation)
		ingame_scoreboard = BoxContainer.new()
		ingame_scoreboard.name = "InGameScoreboard"
		ingame_scoreboard.vertical = true
		ingame_scoreboard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ingame_scoreboard.size_flags_vertical = Control.SIZE_EXPAND_FILL
		ingame_scoreboard.alignment = BoxContainer.ALIGNMENT_CENTER
		
		scoreboard_scroll.add_child(ingame_scoreboard)
		scoreboard_scroll.visible = false
		
		game_content_hbox.add_child(scoreboard_scroll)
		game_content_hbox.move_child(scoreboard_scroll, 0) # Place on the left/top


func go_to_multiplay_menu():
	%MenuScreen.visible = false
	%GameScreen.visible = false
	%VictoryScreen.visible = false
	%MatchDialog.visible = false
	%OptionsScreen.visible = false
	if lobby_screen:
		lobby_screen.visible = false
	if multiplay_menu_screen:
		multiplay_menu_screen.visible = true
	
	status_label.text = "マルチプレイへようこそ！"
	status_label.add_theme_color_override("font_color", Color("#8b8599"))
	adjust_layout_for_device()

func go_to_lobby():
	%MenuScreen.visible = false
	%GameScreen.visible = false
	%VictoryScreen.visible = false
	%MatchDialog.visible = false
	%OptionsScreen.visible = false
	if multiplay_menu_screen:
		multiplay_menu_screen.visible = false
	if lobby_screen:
		lobby_screen.visible = true
	
	var display_code = OnlineManager.room_code
	if display_code == "":
		display_code = "----"
	lobby_room_code_label.text = "ルームコード: "
	lobby_room_code.text = display_code
	if OnlineManager.room_code != "" and room_code_input:
		room_code_input.text = OnlineManager.room_code
	lobby_start_btn.visible = OnlineManager.is_host
	_update_lobby_difficulty_ui()
	OnlineManager.turn_order.clear()
	if OnlineManager.is_host and OnlineManager.room_status != OnlineManager.ROOM_STATUS_MATCHING:
		OnlineManager.send_room_status(OnlineManager.ROOM_STATUS_MATCHING)
	
	if lobby_scroll:
		lobby_scroll.visible = true
		
	# Show loading status bar if player data is currently synchronizing
	if OnlineManager.is_lobby_syncing:
		if lobby_loading_indicator:
			lobby_loading_indicator.visible = true
		# Safety fallback timeout (1.5 seconds)
		get_tree().create_timer(1.5).timeout.connect(func():
			if is_instance_valid(lobby_loading_indicator) and lobby_loading_indicator.visible:
				lobby_loading_indicator.visible = false
				OnlineManager.is_lobby_syncing = false
				_on_player_list_updated()
		)
	else:
		if lobby_loading_indicator:
			lobby_loading_indicator.visible = false
			
	adjust_layout_for_device()

func _on_lobby_synced():
	if is_instance_valid(lobby_loading_indicator):
		lobby_loading_indicator.visible = false
	if is_instance_valid(lobby_scroll):
		lobby_scroll.visible = true
	_on_player_list_updated()

func _on_multiplay_btn_pressed():
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
	go_to_multiplay_menu()
	var connected = await OnlineManager.connect_to_nakama()
	if not connected:
		status_label.text = "サーバー接続に失敗しました。"
		status_label.add_theme_color_override("font_color", Color("#ff5555"))

func _on_create_room_pressed(is_private: bool = false):
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
	status_label.text = "部屋を作成中..."
	status_label.add_theme_color_override("font_color", Color("#00f5d4"))
	var success = await OnlineManager.create_room(is_private)
	if not success:
		status_label.text = "部屋の作成に失敗しました。"
		status_label.add_theme_color_override("font_color", Color("#ff5555"))

func _on_join_room_pressed(target_match_id: String = "", target_room_code: String = ""):
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
	var code = target_match_id.strip_edges() if target_match_id != "" else room_code_input.text.strip_edges()
	if code == "":
		status_label.text = "コードを入力してください。"
		status_label.add_theme_color_override("font_color", Color("#ffaa00"))
		return
		
	status_label.text = "部屋に参加中..."
	status_label.add_theme_color_override("font_color", Color("#00f5d4"))
	var success = await OnlineManager.join_room(code, target_room_code)
	if not success:
		if status_label and status_label.text == "部屋に参加中...":
			status_label.text = "部屋への参加に失敗しました。コードを確認してください。"
			status_label.add_theme_color_override("font_color", Color("#ff5555"))

func _on_lobby_leave_pressed():
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
	if OnlineManager.is_host:
		OnlineManager.send_room_dissolved()
	OnlineManager.leave_current_match()
	go_to_menu()

func _on_lobby_start_pressed():
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
		
	total_pairs = grid_size
	var valid_songs = get_valid_songs()
	if valid_songs.is_empty():
		return
		
	var artist_to_songs = {}
	for song_info in valid_songs:
		var song_id = song_info["song_id"]
		var artist = game_data.get(song_id, {}).get("artist", "Unknown")
		if not artist_to_songs.has(artist):
			artist_to_songs[artist] = []
		artist_to_songs[artist].append(song_info)
		
	for artist in artist_to_songs:
		artist_to_songs[artist].shuffle()
		
	var game_songs = []
	var artists = artist_to_songs.keys()
	artists.shuffle()
	
	var artist_indices = {}
	for artist in artists:
		artist_indices[artist] = 0
		
	var has_more_songs = true
	while game_songs.size() < total_pairs and has_more_songs:
		has_more_songs = false
		for artist in artists:
			var idx = artist_indices[artist]
			var songs_list = artist_to_songs[artist]
			if idx < songs_list.size():
				game_songs.append(songs_list[idx])
				artist_indices[artist] = idx + 1
				has_more_songs = true
				if game_songs.size() == total_pairs:
					break
					
	if game_songs.size() < total_pairs:
		var base_songs = game_songs.duplicate()
		while game_songs.size() < total_pairs:
			var shuffled_copies = base_songs.duplicate()
			shuffled_copies.shuffle()
			game_songs.append_array(shuffled_copies)
		game_songs = game_songs.slice(0, total_pairs)
		
	var board_cards = []
	for song_info in game_songs:
		var cuts = song_info["cuts"].duplicate()
		cuts.shuffle()
		var cut_A = cuts[0]
		var cut_B = cuts[1]
		
		var file_A = cut_A if cut_A is String else cut_A.get("file", "")
		var offset_A = 0.0 if cut_A is String else cut_A.get("volume_db_offset", 0.0)
		
		var file_B = cut_B if cut_B is String else cut_B.get("file", "")
		var offset_B = 0.0 if cut_B is String else cut_B.get("volume_db_offset", 0.0)
		
		board_cards.append({
			"song_id": song_info["song_id"],
			"sound_file": file_A,
			"volume_db_offset": offset_A
		})
		board_cards.append({
			"song_id": song_info["song_id"],
			"sound_file": file_B,
			"volume_db_offset": offset_B
		})
		
	board_cards.shuffle()
	
	var pids = OnlineManager.players.keys()
	pids.shuffle()
	
	var first_idx = randi() % pids.size()
	
	OnlineManager.send_game_start(grid_size, board_cards, pids, first_idx)

func _on_search_rooms_pressed():
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()
		
	for child in room_list_container.get_children():
		child.queue_free()
		
	var loading = Label.new()
	loading.text = "検索中..."
	loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_list_container.add_child(loading)
	
	if OnlineManager.client == null or OnlineManager.session == null:
		loading.text = "サーバーに未接続です。"
		return
		
	# 1. Fetch public rooms from storage
	var storage_result = await OnlineManager.client.list_storage_objects_async(OnlineManager.session, "public_rooms", "", 10)
	
	# 2. Fetch currently active match IDs from Nakama to verify room validity
	var matches_result = await OnlineManager.client.list_matches_async(OnlineManager.session, 1, 6, 100, false, "", "")
	loading.queue_free()
	
	if storage_result.is_exception():
		var err = Label.new()
		err.text = "検索エラー: " + storage_result.get_exception().message
		room_list_container.add_child(err)
		return
		
	if matches_result.is_exception():
		var err = Label.new()
		err.text = "検索エラー: " + matches_result.get_exception().message
		room_list_container.add_child(err)
		return
		
	# Store all active match IDs and player counts in a dictionary for quick lookup
	var active_matches = {}
	for m in matches_result.matches:
		active_matches[m.match_id] = m.size
		
	var objects = storage_result.objects
	var displayed_count = 0
	
	for obj in objects:
		var room_data = JSON.parse_string(obj.value)
		if not room_data is Dictionary:
			continue
			
		var m_id = room_data.get("match_id", "")
		var host_name = room_data.get("host_name", "Player")
		var r_code = str(room_data.get("room_code", "")).strip_edges()
		if m_id == "":
			continue
			
		# ONLY display if the match is active (exists in active_matches)
		if not active_matches.has(m_id):
			# Proactively clean up the dead storage object
			var obj_id = NakamaStorageObjectId.new("public_rooms", m_id, obj.user_id, "")
			OnlineManager.client.delete_storage_objects_async(OnlineManager.session, [obj_id])
			continue
			
		var player_count = active_matches.get(m_id, 1)
		
		# すでに最大人数（6人）に達している部屋は検索結果に表示しない
		if player_count >= OnlineManager.MAX_PLAYERS:
			continue
			
		displayed_count += 1
		
		var room_hbox = HBoxContainer.new()
		room_hbox.custom_minimum_size = Vector2(0, 30)
		room_list_container.add_child(room_hbox)
		
		var lbl = Label.new()
		if r_code != "":
			lbl.text = host_name + "の部屋 [" + r_code + "] (" + str(player_count) + "/6人)"
		else:
			lbl.text = host_name + "の部屋 (" + str(player_count) + "/6人)"
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 12)
		room_hbox.add_child(lbl)
		
		var join_room_btn = Button.new()
		join_room_btn.text = "参加"
		join_room_btn.custom_minimum_size = Vector2(60, 24)
		join_room_btn.add_theme_font_size_override("font_size", 11)
		join_room_btn.add_theme_stylebox_override("normal", btn_normal)
		join_room_btn.add_theme_stylebox_override("hover", btn_hover)
		join_room_btn.add_theme_stylebox_override("pressed", btn_pressed)
		
		var target_match_id = m_id
		var target_room_code = r_code
		join_room_btn.pressed.connect(func():
			if target_room_code != "":
				room_code_input.text = target_room_code
			_on_join_room_pressed(target_match_id, target_room_code)
		)
		room_hbox.add_child(join_room_btn)
		
	if displayed_count == 0:
		var empty_lbl = Label.new()
		empty_lbl.text = "公開中の部屋が見つかりませんでした。"
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 12)
		room_list_container.add_child(empty_lbl)

func _on_player_list_updated():
	if not OnlineManager.is_multiplayer:
		return
		
	if lobby_screen and lobby_screen.visible:
		if lobby_player_count_label:
			lobby_player_count_label.text = "人数: " + str(OnlineManager.players.size()) + " / 6"
		if lobby_room_code and OnlineManager.room_code != "":
			lobby_room_code.text = OnlineManager.room_code
		if room_code_input and OnlineManager.room_code != "":
			room_code_input.text = OnlineManager.room_code
		_update_lobby_difficulty_ui()
			
		# Avoid duplicate username inside the lobby only after initial sync is complete
		if not OnlineManager.is_lobby_syncing:
			var other_names = []
			for pid in OnlineManager.players:
				if pid != OnlineManager.my_session_id and OnlineManager.players[pid].get("is_synced", true):
					other_names.append(OnlineManager.players[pid].get("name", ""))
					
			if other_names.has(OnlineManager.my_display_name):
				var available_users = []
				for user_info in AUTO_USER_LIST:
					if not other_names.has(user_info["name"]):
						available_users.append(user_info)
				
				if not available_users.is_empty():
					var new_user = available_users[randi() % available_users.size()]
					OnlineManager.my_display_name = new_user["name"]
					if new_user["tags"].is_empty():
						OnlineManager.my_pin = DEFAULT_TAG
					else:
						OnlineManager.my_pin = new_user["tags"][randi() % new_user["tags"].size()]
					
					# Sync rename to server
					OnlineManager.send_player_update()
					
					# Sync change to local UI if NameEdit field is already constructed
					var my_entry = lobby_player_list.find_child(OnlineManager.my_session_id, false, false)
					if my_entry:
						var name_edit = my_entry.find_child("NameEdit", false, false)
						if name_edit:
							name_edit.text = OnlineManager.my_display_name
			
		# 1. Clean up entries of disconnected/removed players or duplicate node instances
		var seen_pids = {}
		for child in lobby_player_list.get_children():
			if not OnlineManager.players.has(child.name) or seen_pids.has(child.name):
				lobby_player_list.remove_child(child)
				child.queue_free()
			else:
				seen_pids[child.name] = true
				
		# 2. Add or update active players
		for pid in OnlineManager.players:
			var player_info = OnlineManager.players[pid]
			var is_me = (pid == OnlineManager.my_session_id)
			
			var entry_hbox = lobby_player_list.find_child(pid, false, false)
			if entry_hbox == null:
				entry_hbox = HBoxContainer.new()
				entry_hbox.name = pid
				entry_hbox.custom_minimum_size = Vector2(0, 40)
				entry_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
				lobby_player_list.add_child(entry_hbox)
				
				var _host_lbl = Label.new()
				_host_lbl.name = "Crown"
				_host_lbl.add_theme_font_size_override("font_size", 14)
				entry_hbox.add_child(_host_lbl)
				
				if is_me:
					var name_edit = LineEdit.new()
					name_edit.name = "NameEdit"
					name_edit.text = player_info["name"]
					name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					name_edit.custom_minimum_size = Vector2(0, 30)
					
					var name_style = StyleBoxFlat.new()
					name_style.bg_color = Color("#240046")
					name_style.border_width_left = 1
					name_style.border_width_top = 1
					name_style.border_width_right = 1
					name_style.border_width_bottom = 1
					name_style.border_color = Color("#00f5d4")
					name_style.corner_radius_top_left = 4
					name_style.corner_radius_top_right = 4
					name_style.corner_radius_bottom_left = 4
					name_style.corner_radius_bottom_right = 4
					name_edit.add_theme_stylebox_override("normal", name_style)
					
					name_edit.text_submitted.connect(func(new_text):
						new_text = new_text.strip_edges()
						if new_text != "":
							OnlineManager.my_display_name = new_text
							OnlineManager.send_player_update()
					)
					entry_hbox.add_child(name_edit)
					
					var sync_btn = Button.new()
					sync_btn.name = "SyncBtn"
					sync_btn.text = ""
					sync_btn.icon = load("res://assets/icons/check.svg")
					sync_btn.expand_icon = true
					sync_btn.custom_minimum_size = Vector2(30, 20)
					sync_btn.tooltip_text = "名前を同期 (Sync Name)"
					
					var sync_style_normal = StyleBoxFlat.new()
					sync_style_normal.bg_color = Color("#00f5d4")
					sync_style_normal.corner_radius_top_left = 4
					sync_style_normal.corner_radius_top_right = 4
					sync_style_normal.corner_radius_bottom_left = 4
					sync_style_normal.corner_radius_bottom_right = 4
					
					var sync_style_hover = StyleBoxFlat.new()
					sync_style_hover.bg_color = Color("#00e0c2")
					sync_style_hover.corner_radius_top_left = 4
					sync_style_hover.corner_radius_top_right = 4
					sync_style_hover.corner_radius_bottom_left = 4
					sync_style_hover.corner_radius_bottom_right = 4
					
					var sync_style_pressed = StyleBoxFlat.new()
					sync_style_pressed.bg_color = Color("#00a892")
					sync_style_pressed.corner_radius_top_left = 4
					sync_style_pressed.corner_radius_top_right = 4
					sync_style_pressed.corner_radius_bottom_left = 4
					sync_style_pressed.corner_radius_bottom_right = 4
					
					sync_btn.add_theme_stylebox_override("normal", sync_style_normal)
					sync_btn.add_theme_stylebox_override("hover", sync_style_hover)
					sync_btn.add_theme_stylebox_override("pressed", sync_style_pressed)
					sync_btn.add_theme_color_override("icon_normal_color", Color("#000000"))
					sync_btn.add_theme_color_override("icon_hover_color", Color("#000000"))
					sync_btn.add_theme_color_override("icon_pressed_color", Color("#ffffff"))
					
					sync_btn.pressed.connect(func():
						var new_text = name_edit.text.strip_edges()
						if new_text != "":
							OnlineManager.my_display_name = new_text
							OnlineManager.send_player_update()
					)
					entry_hbox.add_child(sync_btn)
					
					var pin_opt = OptionButton.new()
					pin_opt.name = "PinOpt"
					pin_opt.add_theme_constant_override("icon_max_width", 20)
					var popup = pin_opt.get_popup()
					popup.add_theme_constant_override("icon_max_width", 20)
					
					for j in range(MULTIPLAY_PINS.size()):
						var path = MULTIPLAY_PINS[j]
						var texture = load(path)
						pin_opt.add_icon_item(texture, "", j)
					pin_opt.custom_minimum_size = Vector2(30, 30)
					pin_opt.item_selected.connect(func(selected_idx):
						if selected_idx >= 0 and selected_idx < MULTIPLAY_PINS.size():
							OnlineManager.my_pin = MULTIPLAY_PINS[selected_idx]
							OnlineManager.send_player_update()
					)
					entry_hbox.add_child(pin_opt)
				else:
					var name_lbl = Label.new()
					name_lbl.name = "NameLabel"
					name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					name_lbl.add_theme_font_size_override("font_size", 14)
					entry_hbox.add_child(name_lbl)
					
					var pin_lbl = TextureRect.new()
					pin_lbl.name = "PinLabel"
					pin_lbl.custom_minimum_size = Vector2(20, 20)
					pin_lbl.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
					pin_lbl.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
					entry_hbox.add_child(pin_lbl)
			
			# Update entries in-place
			var host_lbl = entry_hbox.get_node("Crown")
			host_lbl.text = "部屋主" if player_info["is_host"] else "   "
			
			if is_me:
				var pin_opt = entry_hbox.get_node("PinOpt")
				var idx = MULTIPLAY_PINS.find(player_info["pin"])
				if idx != -1 and pin_opt.selected != idx:
					pin_opt.select(idx)
			else:
				var name_lbl = entry_hbox.get_node("NameLabel")
				var pin_lbl = entry_hbox.get_node("PinLabel")
				if not player_info.get("is_synced", true):
					name_lbl.text = "同期中..."
					name_lbl.add_theme_color_override("font_color", Color("#8b8599"))
					pin_lbl.texture = null
				else:
					name_lbl.text = player_info["name"]
					name_lbl.remove_theme_color_override("font_color")
					if player_info["pin"] != "":
						pin_lbl.texture = load(player_info["pin"])
						pin_lbl.modulate = Color(1, 1, 1)
					else:
						pin_lbl.texture = null
				
		# If all players in the room are now synced, dismiss the loading indicator immediately
		if OnlineManager.is_lobby_syncing:
			var all_synced = true
			for pid in OnlineManager.players:
				if not OnlineManager.players[pid].get("is_synced", false):
					all_synced = false
					break
			if all_synced:
				OnlineManager.is_lobby_syncing = false
				if is_instance_valid(lobby_loading_indicator):
					lobby_loading_indicator.visible = false
				if is_instance_valid(lobby_scroll):
					lobby_scroll.visible = true

		lobby_start_btn.visible = OnlineManager.is_host
		
	if ingame_scoreboard and ingame_scoreboard.visible:
		_update_ingame_scoreboard()

func _update_ingame_scoreboard():
	if not ingame_scoreboard:
		return
	for child in ingame_scoreboard.get_children():
		child.queue_free()
		
	var turn_player_id = OnlineManager.get_current_turn_player_id()
	var pids = OnlineManager.turn_order.duplicate()
	if pids.is_empty():
		pids = OnlineManager.players.keys()
		
	var is_phone = isSmartPhone()
	
	# On smartphone: display the currently playing user first, followed by remaining players in rotation order
	if is_phone and turn_player_id != "" and pids.has(turn_player_id):
		var turn_idx = pids.find(turn_player_id)
		pids = pids.slice(turn_idx) + pids.slice(0, turn_idx)
	
	for pid in pids:
		if not OnlineManager.players.has(pid):
			continue
		var player_info = OnlineManager.players[pid]
		var score = OnlineManager.scores.get(pid, 0)
		var is_current_turn = (pid == turn_player_id)
		var is_me = (pid == OnlineManager.my_session_id)
		
		var panel = PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_PASS
		if is_phone:
			panel.custom_minimum_size = Vector2(200, 68)
		else:
			panel.custom_minimum_size = Vector2(220, 70)
		
		var style = StyleBoxFlat.new()
		style.corner_radius_top_left = 10
		style.corner_radius_top_right = 10
		style.corner_radius_bottom_left = 10
		style.corner_radius_bottom_right = 10
		if is_phone:
			style.content_margin_left = 10
			style.content_margin_right = 10
			style.content_margin_top = 6
			style.content_margin_bottom = 6
		else:
			style.content_margin_left = 12
			style.content_margin_right = 12
			style.content_margin_top = 10
			style.content_margin_bottom = 10
		
		if is_current_turn:
			style.bg_color = Color("#3c096c")
			style.border_width_left = 3
			style.border_width_top = 3
			style.border_width_right = 3
			style.border_width_bottom = 3
			style.border_color = Color("#00f5d4")
			style.shadow_color = Color(0, 245, 212, 0.3)
			style.shadow_size = 6
		elif is_me:
			style.bg_color = Color("#220838")
			style.border_width_left = 2
			style.border_width_top = 2
			style.border_width_right = 2
			style.border_width_bottom = 2
			style.border_color = Color("#9d4edd")
			style.shadow_color = Color(0.6, 0.3, 0.9, 0.2)
			style.shadow_size = 4
		else:
			style.bg_color = Color("#120024")
			style.border_width_left = 1
			style.border_width_top = 1
			style.border_width_right = 1
			style.border_width_bottom = 1
			style.border_color = Color("#5a189a")
			style.shadow_size = 0
			
		panel.add_theme_stylebox_override("panel", style)
		ingame_scoreboard.add_child(panel)
		
		var main_hbox = HBoxContainer.new()
		main_hbox.mouse_filter = Control.MOUSE_FILTER_PASS
		main_hbox.add_theme_constant_override("separation", 10)
		panel.add_child(main_hbox)
		
		# Pin Icon
		var pin_val = player_info.get("pin", "")
		if pin_val == "":
			pin_val = DEFAULT_TAG
			
		if pin_val.begins_with("res://") or ResourceLoader.exists(pin_val):
			var pin_icon = TextureRect.new()
			pin_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pin_icon.texture = load(pin_val)
			var icon_sz = 26 if is_phone else 32
			pin_icon.custom_minimum_size = Vector2(icon_sz, icon_sz)
			pin_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			pin_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			main_hbox.add_child(pin_icon)
		else:
			var pin_lbl = Label.new()
			pin_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pin_lbl.text = pin_val
			pin_lbl.add_theme_font_size_override("font_size", 20 if is_phone else 24)
			pin_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			main_hbox.add_child(pin_lbl)
		
		# VBox for Name and Score info
		var info_vbox = VBoxContainer.new()
		info_vbox.mouse_filter = Control.MOUSE_FILTER_PASS
		info_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vbox.add_theme_constant_override("separation", 2)
		info_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		main_hbox.add_child(info_vbox)
		
		# Name Label
		var name_hbox = HBoxContainer.new()
		name_hbox.mouse_filter = Control.MOUSE_FILTER_PASS
		name_hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_vbox.add_child(name_hbox)
		
		var name_lbl = Label.new()
		name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var display_name = player_info["name"]
		if is_me:
			display_name += " (You)"
		name_lbl.text = display_name
		name_lbl.add_theme_font_size_override("font_size", 13 if is_phone else 14)
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		
		if is_current_turn:
			name_lbl.add_theme_color_override("font_color", Color("#00f5d4"))
			name_lbl.text = "▶ " + name_lbl.text
		elif is_me:
			name_lbl.add_theme_color_override("font_color", Color("#e0aaff"))
		else:
			name_lbl.add_theme_color_override("font_color", Color("#ffffff"))
		name_hbox.add_child(name_lbl)
		
		# Score Label
		var score_lbl = Label.new()
		score_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		score_lbl.text = "ペア数: " + str(score)
		score_lbl.add_theme_font_size_override("font_size", 11)
		score_lbl.add_theme_color_override("font_color", Color("#ffaa00") if score > 0 else Color("#8b8599"))
		info_vbox.add_child(score_lbl)
		
		# Badges (Turn badge / You badge)
		var badges_vbox = VBoxContainer.new()
		badges_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badges_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		badges_vbox.add_theme_constant_override("separation", 3)
		main_hbox.add_child(badges_vbox)
		
		if is_current_turn:
			var turn_badge_panel = PanelContainer.new()
			turn_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var badge_style = StyleBoxFlat.new()
			badge_style.bg_color = Color("#00f5d4")
			badge_style.corner_radius_top_left = 4
			badge_style.corner_radius_top_right = 4
			badge_style.corner_radius_bottom_left = 4
			badge_style.corner_radius_bottom_right = 4
			badge_style.content_margin_left = 5
			badge_style.content_margin_right = 5
			badge_style.content_margin_top = 2
			badge_style.content_margin_bottom = 2
			turn_badge_panel.add_theme_stylebox_override("panel", badge_style)
			
			var badge_lbl = Label.new()
			badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			badge_lbl.text = "手番"
			badge_lbl.add_theme_font_size_override("font_size", 10)
			badge_lbl.add_theme_color_override("font_color", Color("#000000"))
			turn_badge_panel.add_child(badge_lbl)
			badges_vbox.add_child(turn_badge_panel)
			
		if is_me:
			var you_badge_panel = PanelContainer.new()
			you_badge_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var you_style = StyleBoxFlat.new()
			you_style.bg_color = Color("#7209b7")
			you_style.border_width_left = 1
			you_style.border_width_top = 1
			you_style.border_width_right = 1
			you_style.border_width_bottom = 1
			you_style.border_color = Color("#c77dff")
			you_style.corner_radius_top_left = 4
			you_style.corner_radius_top_right = 4
			you_style.corner_radius_bottom_left = 4
			you_style.corner_radius_bottom_right = 4
			you_style.content_margin_left = 5
			you_style.content_margin_right = 5
			you_style.content_margin_top = 2
			you_style.content_margin_bottom = 2
			you_badge_panel.add_theme_stylebox_override("panel", you_style)
			
			var you_lbl = Label.new()
			you_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			you_lbl.text = "You"
			you_lbl.add_theme_font_size_override("font_size", 10)
			you_lbl.add_theme_color_override("font_color", Color("#ffffff"))
			you_badge_panel.add_child(you_lbl)
			badges_vbox.add_child(you_badge_panel)
		
	if is_phone and scoreboard_scroll:
		scoreboard_scroll.scroll_horizontal = 0

func _on_connection_status_changed(status_text: String, is_success: bool):
	if status_label:
		status_label.text = status_text
		if is_success:
			status_label.add_theme_color_override("font_color", Color("#00f5d4"))
		else:
			status_label.add_theme_color_override("font_color", Color("#ff5555"))

func _on_match_joined(_match_id_str: String):
	if OnlineManager.room_code != "" and room_code_input:
		room_code_input.text = OnlineManager.room_code
	go_to_lobby()
	_on_player_list_updated()

func _on_online_room_status_changed(new_status: String):
	print("Room status changed: ", new_status)
	if new_status == OnlineManager.ROOM_STATUS_PLAYING:
		if lobby_screen and lobby_screen.visible:
			print("Matching room: received playing status, transitioning to game screen.")
			lobby_screen.visible = false
			if multiplay_menu_screen:
				multiplay_menu_screen.visible = false
			%MenuScreen.visible = false
			%GameScreen.visible = true
			if not OnlineManager.current_game_start_data.is_empty():
				var d = OnlineManager.current_game_start_data
				var gsz = int(d.get("grid_size", 4))
				var c = d.get("cards", [])
				var t_order = d.get("turn_order", [])
				var f_idx = int(d.get("first_turn_idx", 0))
				_on_online_game_started(gsz, c, t_order, f_idx)
	elif new_status == OnlineManager.ROOM_STATUS_MATCHING:
		if is_multiplayer_mode and not (%GameScreen.visible and not %VictoryScreen.visible):
			go_to_lobby()

func _on_online_game_started(online_grid_size: int, cards: Array, start_turn_order: Array, first_turn_idx: int):
	# If already initialized and playing this board, avoid double reinitialization
	if is_multiplayer_mode and %GameScreen.visible and (lobby_screen == null or not lobby_screen.visible) and current_board_cards == cards:
		return
		
	if start_turn_order.size() > 0:
		OnlineManager.turn_order = start_turn_order
		OnlineManager.current_turn_index = first_turn_idx
		
	is_multiplayer_mode = true
	grid_size = online_grid_size
	total_pairs = grid_size
	
	%MenuScreen.visible = false
	if multiplay_menu_screen:
		multiplay_menu_screen.visible = false
	if lobby_screen:
		lobby_screen.visible = false
	%GameScreen.visible = true
	%VictoryScreen.visible = false
	%MatchDialog.visible = false
	%OptionsScreen.visible = false
	_is_victory_pending = false
	
	selected_cards.clear()
	matched_pairs = 0
	turns_taken = 0
	
	is_input_locked = not OnlineManager.is_my_turn()
	
	song_play_starts.clear()
	song_listening_durations.clear()
	pinned_card = null
	player_pinned_cards.clear()
	_last_notified_turn_player_id = ""
	
	%TurnsPanel.visible = false
	%RestartBtn.visible = false
	_update_stats_labels_text()
	
	if scoreboard_scroll:
		scoreboard_scroll.visible = true
	if ingame_scoreboard:
		ingame_scoreboard.visible = true
		adjust_layout_for_device()
		_update_ingame_scoreboard()
		
	create_board_cards(cards)
	reset_turn_timer()
	
	var first_turn_pid = ""
	if first_turn_idx >= 0 and first_turn_idx < start_turn_order.size():
		first_turn_pid = start_turn_order[first_turn_idx]
	_show_turn_notification(first_turn_pid, true)

var _last_notified_turn_player_id: String = ""

func _show_turn_notification(turn_player_id: String = "", is_game_start: bool = false):
	if not is_multiplayer_mode:
		return
	if turn_player_id == "":
		turn_player_id = OnlineManager.get_current_turn_player_id()
		
	if not is_game_start and turn_player_id != "" and turn_player_id == _last_notified_turn_player_id:
		return
	_last_notified_turn_player_id = turn_player_id

	var is_turn_mine = (turn_player_id == OnlineManager.my_session_id) if turn_player_id != "" else OnlineManager.is_my_turn()
	if is_turn_mine:
		if is_game_start:
			show_toast_notification("ゲーム開始！ あなたの手番から始まります")
		else:
			show_toast_notification("あなたの手番です")
	else:
		var p_name = "Player"
		if OnlineManager.players.has(turn_player_id):
			p_name = OnlineManager.players[turn_player_id].get("name", "Player")
		if is_game_start:
			show_toast_notification("ゲーム開始！ " + p_name + " さんの手番から始まります")

func _on_online_card_flipped(card_idx: int):
	_on_online_card_flipped_action(card_idx)

func _on_online_card_flipped_action(card_idx: int):
	_flip_back_mismatched_cards()
	var card_node = %CardGrid.get_child(card_idx)
	if card_node:
		card_node.flip_to_front()
		selected_cards.append(card_node)

func _on_online_card_matched(first_idx: int, second_idx: int, song_id: String):
	_handle_card_match(first_idx, second_idx, song_id)

func _on_online_card_mismatched(first_idx: int, second_idx: int):
	_handle_card_mismatch(first_idx, second_idx)

func _on_online_card_pin(card_idx: int, player_session_id: String, pin_emoji: String, is_pinned_state: bool):
	var card_node = %CardGrid.get_child(card_idx)
	if card_node:
		if is_pinned_state:
			# Unpin previous card for this player
			if player_pinned_cards.has(player_session_id):
				var old_card = player_pinned_cards[player_session_id]
				if is_instance_valid(old_card) and old_card != card_node:
					old_card.set_player_pin(player_session_id, "", false)
			player_pinned_cards[player_session_id] = card_node
		else:
			if player_pinned_cards.get(player_session_id) == card_node:
				player_pinned_cards.erase(player_session_id)
				
		card_node.set_player_pin(player_session_id, pin_emoji, is_pinned_state)

func _on_online_dialog_closed():
	_execute_dialog_close()

func _on_online_match_left():
	hide_reconnect_overlay()
	go_to_menu()

func _on_replay_btn_pressed():
	if is_multiplayer_mode:
		if OnlineManager.is_host:
			_on_lobby_start_pressed()
		else:
			go_to_lobby()
	else:
		start_game()

func _on_share_btn_pressed():
	var max_duration = 0.0
	var longest_song_id = ""
	for song_id in song_listening_durations:
		var duration = song_listening_durations[song_id]
		if duration > max_duration:
			max_duration = duration
			longest_song_id = song_id

	var artist_name = "Unknown"
	var song_title = "Unknown"
	var song_link = ""
	
	if longest_song_id != "":
		var song_info = game_data.get(longest_song_id, {})
		if not song_info.is_empty():
			song_title = song_info.get("title", "Unknown")
			artist_name = song_info.get("artist", "Unknown")
			song_link = song_info.get("link", "")

	var tweet_text = ""
	if is_multiplayer_mode:
		var ranking = []
		for pid in OnlineManager.players:
			ranking.append({
				"session_id": pid,
				"score": OnlineManager.scores.get(pid, 0)
			})
		ranking.sort_custom(func(a, b): return a["score"] > b["score"])
		
		var my_rank = 1
		for i in range(ranking.size()):
			if ranking[i]["session_id"] == OnlineManager.my_session_id:
				my_rank = i + 1
				break
		
		tweet_text = "あなたの順位は%d位でした！おめでとうございます！！\n\n" % my_rank
	else:
		var total_cards = grid_size * 2
		tweet_text = "おめでとうございます！%d枚を%dターンで全て揃えました\n\n" % [total_cards, turns_taken]
		
	tweet_text += "最も長く聴いた曲は%sの%sです！\n" % [artist_name, song_title]
	if song_link != "":
		tweet_text += "%s　\n" % song_link
	tweet_text += "\n#RkMusic神経衰弱"
	
	var _url_encoded = tweet_text.uri_encode()
	OS.shell_open("https://twitter.com/intent/tweet?text=%s" % _url_encoded)

func _on_online_connection_lost():
	show_reconnect_overlay("接続が切れました。再接続しています...")

func _on_online_reconnected():
	hide_reconnect_overlay()

func _on_online_turn_changed(current_player_id: String):
	if is_multiplayer_mode:
		if not %MatchDialog.visible and not _is_victory_pending and selected_cards.size() < 2:
			is_input_locked = not OnlineManager.is_my_turn()
		reset_turn_timer()
		if ingame_scoreboard and ingame_scoreboard.visible:
			_update_ingame_scoreboard()
		
		_show_turn_notification(current_player_id, false)

func _on_online_player_session_id_changed(old_id: String, new_id: String):
	for child in %CardGrid.get_children():
		if child.has_method("update_pin_session_id"):
			child.update_pin_session_id(old_id, new_id)

func _on_online_game_state_synced(state_data: Dictionary):
	is_multiplayer_mode = true
	grid_size = int(state_data.get("grid_size", 4))
	total_pairs = grid_size
	
	%MenuScreen.visible = false
	if lobby_screen:
		lobby_screen.visible = false
	%GameScreen.visible = true
	%VictoryScreen.visible = false
	%MatchDialog.visible = false
	%OptionsScreen.visible = false
	_is_victory_pending = false
	
	selected_cards.clear()
	song_play_starts.clear()
	song_listening_durations.clear()
	pinned_card = null
	player_pinned_cards.clear()
	
	%TurnsPanel.visible = false
	%RestartBtn.visible = false
	
	OnlineManager.turn_order = state_data.get("turn_order", [])
	OnlineManager.current_turn_index = int(state_data.get("current_turn_idx", 0))
	
	var sync_scores = state_data.get("scores", {})
	for pid in sync_scores:
		OnlineManager.scores[pid] = int(sync_scores[pid])
		
	var sync_players = state_data.get("players", {})
	for pid in sync_players:
		OnlineManager.players[pid] = sync_players[pid]
		
	var matched_indices = state_data.get("matched_indices", [])
	matched_pairs = matched_indices.size() / 2
	_update_stats_labels_text()
	
	var cards = state_data.get("cards", [])
	create_board_cards(cards)
	
	await get_tree().process_frame
	
	var grid = %CardGrid
	if grid:
		for idx in matched_indices:
			if idx < grid.get_child_count():
				var card = grid.get_child(idx)
				card.state = card.State.STATE_MATCHED
				card.update_visuals()
				
		var selected_indices = state_data.get("selected_indices", [])
		for idx in selected_indices:
			if idx < grid.get_child_count():
				var card = grid.get_child(idx)
				card.state = card.State.STATE_FRONT
				card.update_visuals()
				selected_cards.append(card)
				
		var card_pins = state_data.get("card_pins", {})
		for idx_str in card_pins:
			var idx = int(idx_str)
			if idx < grid.get_child_count():
				var card = grid.get_child(idx)
				var pins_list = card_pins[idx_str]
				for pin_info in pins_list:
					card.set_player_pin(pin_info.get("pid", ""), pin_info.get("pin", ""), true)
					
	if scoreboard_scroll:
		scoreboard_scroll.visible = true
	if ingame_scoreboard:
		ingame_scoreboard.visible = true
		adjust_layout_for_device()
		_update_ingame_scoreboard()
		
	is_input_locked = not OnlineManager.is_my_turn()
	reset_turn_timer()
	
	_show_turn_notification("", false)

func show_reconnect_overlay(message: String):
	if reconnect_overlay == null:
		reconnect_overlay = ColorRect.new()
		reconnect_overlay.color = Color(0, 0, 0, 0.75)
		reconnect_overlay.anchors_preset = Control.PRESET_FULL_RECT
		reconnect_overlay.layout_mode = 1
		
		var center = CenterContainer.new()
		center.name = "Center"
		center.anchors_preset = Control.PRESET_FULL_RECT
		center.layout_mode = 1
		reconnect_overlay.add_child(center)
		
		var vbox = VBoxContainer.new()
		vbox.name = "VBox"
		vbox.add_theme_constant_override("separation", 15)
		center.add_child(vbox)
		
		var label = Label.new()
		label.name = "MsgLabel"
		label.text = message
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 20)
		label.add_theme_color_override("font_color", Color("#00f5d4"))
		vbox.add_child(label)
		
		var cancel_btn = Button.new()
		cancel_btn.text = "諦めてメニューに戻る"
		cancel_btn.custom_minimum_size = Vector2(200, 40)
		cancel_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cancel_btn.pressed.connect(func():
			if has_node("/root/SFX"):
				get_node("/root/SFX").play_click()
			hide_reconnect_overlay()
			OnlineManager.leave_current_match()
		)
		cancel_btn.add_theme_stylebox_override("normal", btn_normal)
		cancel_btn.add_theme_stylebox_override("hover", btn_hover)
		cancel_btn.add_theme_stylebox_override("pressed", btn_pressed)
		cancel_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		vbox.add_child(cancel_btn)
		
		add_child(reconnect_overlay)
	else:
		reconnect_overlay.get_node("Center/VBox/MsgLabel").text = message
	reconnect_overlay.visible = true

func hide_reconnect_overlay():
	if reconnect_overlay != null:
		reconnect_overlay.visible = false

func _on_online_match_rejected(reason: String):
	go_to_multiplay_menu()
	if status_label:
		status_label.text = reason
		status_label.add_theme_color_override("font_color", Color("#ff5555"))

func reset_turn_timer():
	if not is_multiplayer_mode:
		is_timer_active = false
		return
	turn_time_left = 90.0
	has_shown_30s_warning = false
	is_timer_active = true

func stop_turn_timer():
	is_timer_active = false

func show_toast_notification(text: String, duration: float = 3.0):
	if is_instance_valid(active_toast_node):
		active_toast_node.queue_free()
		active_toast_node = null
		
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_warning()
		
	var toast = PanelContainer.new()
	active_toast_node = toast
	toast.custom_minimum_size = Vector2(250, 50)
	toast.layout_mode = 1
	toast.modulate.a = 0.0
	
	var style = StyleBoxFlat.new()
	style.bg_color = Color("#1e1b24cc")
	style.border_width_bottom = 2
	style.border_width_top = 2
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_color = Color("#ff9f1c")
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.content_margin_left = 15
	style.content_margin_right = 15
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	toast.add_theme_stylebox_override("panel", style)
	
	var label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color("#ff9f1c"))
	toast.add_child(label)
	
	add_child(toast)
	
	# Explicitly set anchors and offsets to avoid issues with uninitialized sizes during instantiation
	toast.anchor_left = 0.5
	toast.anchor_right = 0.5
	toast.anchor_top = 0.0
	toast.anchor_bottom = 0.0
	
	toast.offset_left = -125 # -width / 2
	toast.offset_right = 125 # width / 2
	toast.offset_top = 20 # top margin
	toast.offset_bottom = 70 # top margin + height (20 + 50)
	
	toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast.grow_vertical = Control.GROW_DIRECTION_END
	
	var tween = create_tween()
	tween.tween_property(toast, "modulate:a", 1.0, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_interval(duration)
	tween.tween_property(toast, "modulate:a", 0.0, 0.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_callback(func():
		if is_instance_valid(toast):
			if active_toast_node == toast:
				active_toast_node = null
			toast.queue_free()
	)

func _process(delta):
	if not is_multiplayer_mode or not is_timer_active:
		return
		
	if OnlineManager.is_my_turn():
		turn_time_left -= delta
		if turn_time_left <= 30.0 and not has_shown_30s_warning:
			has_shown_30s_warning = true
			show_toast_notification("残り30秒")
		if turn_time_left <= 0.0:
			is_timer_active = false
			show_toast_notification("時間切れ！ターンをスキップします", 2.0)
			OnlineManager.send_skip_turn()
	elif OnlineManager.is_host:
		turn_time_left -= delta
		if turn_time_left <= -3.0:
			is_timer_active = false
			print("Host: Active player turn timed out. Forcing skip.")
			OnlineManager.send_skip_turn()

func _input(event: InputEvent):
	if not %GameScreen.visible:
		return
		
	var grid_scroll = %CardGridScroll
	var sb_scroll = scoreboard_scroll if scoreboard_scroll and scoreboard_scroll.is_inside_tree() and scoreboard_scroll.is_visible_in_tree() else null
	
	var is_press = false
	var is_release = false
	var is_motion = false
	var pos = Vector2.ZERO
	
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		is_press = event.pressed
		is_release = not event.pressed
		pos = event.global_position
	elif event is InputEventScreenTouch:
		is_press = event.pressed
		is_release = not event.pressed
		pos = event.position
	elif event is InputEventMouseMotion:
		is_motion = true
		pos = event.global_position
	elif event is InputEventScreenDrag:
		is_motion = true
		pos = event.position
		
	if is_press:
		if sb_scroll and sb_scroll.get_global_rect().has_point(pos):
			is_dragging_scoreboard = true
			drag_start_sb_mouse_pos = pos
			drag_start_sb_scroll_pos = sb_scroll.scroll_horizontal
		elif grid_scroll and grid_scroll.is_inside_tree() and grid_scroll.is_visible_in_tree():
			if grid_scroll.get_global_rect().has_point(pos):
				is_dragging_grid = true
				drag_start_mouse_pos = pos
				drag_start_scroll_pos = Vector2(grid_scroll.scroll_horizontal, grid_scroll.scroll_vertical)
	elif is_release:
		is_dragging_grid = false
		is_dragging_scoreboard = false
	elif is_motion:
		if is_dragging_scoreboard and sb_scroll:
			var diff_x = pos.x - drag_start_sb_mouse_pos.x
			sb_scroll.scroll_horizontal = int(drag_start_sb_scroll_pos - diff_x)
		elif is_dragging_grid and grid_scroll:
			var diff = pos - drag_start_mouse_pos
			grid_scroll.scroll_horizontal = int(drag_start_scroll_pos.x - diff.x)
			grid_scroll.scroll_vertical = int(drag_start_scroll_pos.y - diff.y)

func isSmartPhone() -> bool:
	var window_size = get_viewport().size
	
	# 縦幅の方が横幅より大きければ（縦長なら）スマホ用レイアウト
	if window_size.y > window_size.x:
		return true
	return false

func _update_stats_labels_text():
	if %TurnsLabel:
		%TurnsLabel.text = "ターン数: " + str(turns_taken)
			
	if %PairsLabel:
		%PairsLabel.text = "ペア数: " + str(matched_pairs) + " / " + str(total_pairs)

func adjust_layout_for_device():
	var is_phone = isSmartPhone()
	
	# Adjust button padding (content margins in all directions on mobile)
	var btn_margin = 20.0 if is_phone else -1.0
	for sb in [btn_normal, btn_hover, btn_pressed, btn_active]:
		if sb:
			sb.content_margin_left = btn_margin
			sb.content_margin_top = btn_margin
			sb.content_margin_right = btn_margin
			sb.content_margin_bottom = btn_margin

	# Adjust font sizes (1.5x on mobile)
	var font_scale: float = 1.5 if is_phone else 1.0
	if self.theme:
		self.theme.default_font_size = int(round(16 * font_scale))
		self.theme.set_font_size("font_size", "Button", int(round(16 * font_scale)))

	var button_font_sizes = {
		%StartBtn: 20,
		%OptionsBtn: 18,
		%ShareBtn: 16,
		%ReplayBtn: 16,
		%VictoryMenuBtn: 16,
		%DialogCloseBtn: 16,
		%OptionsBackBtn: 16,
		%MenuBtn: 16,
		%RestartBtn: 16,
		%ResolutionBtn: 16,
	}
	if %VolumeSampleBtn:
		button_font_sizes[%VolumeSampleBtn] = 16
	if multiplay_btn:
		button_font_sizes[multiplay_btn] = 18

	for btn_node in button_font_sizes:
		if btn_node and is_instance_valid(btn_node):
			var base_s = button_font_sizes[btn_node]
			btn_node.add_theme_font_size_override("font_size", int(round(base_s * font_scale)))

	var label_font_sizes = {
		%TurnsLabel: 16,
		%PairsLabel: 16,
		%Subtitle: 16,
		%DifficultyLabel: 14,
		%DifficultyValueLabel: 18,
		%VolumeLabel: 14,
		%ResolutionLabel: 14,
		%VictorySubTitle: 18,
		%VictoryStats: 18,
		%VictorySongLabel: 12,
		%VictoryArtistLabel: 18,
		%DialogArtistLabel: 18,
	}
	for lbl_node in label_font_sizes:
		if lbl_node and is_instance_valid(lbl_node):
			var base_s = label_font_sizes[lbl_node]
			lbl_node.add_theme_font_size_override("font_size", int(round(base_s * font_scale)))
	
	# Adjust Menu Screen VBox size
	var menu_vbox = %MenuScreen.get_node_or_null("VBox")
	if menu_vbox:
		if is_phone:
			menu_vbox.custom_minimum_size.x = 320
		else:
			menu_vbox.custom_minimum_size.x = 400
			
	# Adjust Options Screen VBox size
	var options_vbox = %OptionsScreen.get_node_or_null("OptionsPanel/VBox")
	if options_vbox:
		if is_phone:
			options_vbox.custom_minimum_size.x = 280
		else:
			options_vbox.custom_minimum_size.x = 320
			
	# Adjust Game Screen margins
	if %GameScreen:
		if is_phone:
			%GameScreen.add_theme_constant_override("margin_left", 12)
			%GameScreen.add_theme_constant_override("margin_right", 12)
			%GameScreen.add_theme_constant_override("margin_top", 12)
			%GameScreen.add_theme_constant_override("margin_bottom", 12)
		else:
			%GameScreen.add_theme_constant_override("margin_left", 30)
			%GameScreen.add_theme_constant_override("margin_right", 30)
			%GameScreen.add_theme_constant_override("margin_top", 20)
			%GameScreen.add_theme_constant_override("margin_bottom", 20)
			
	# Adjust Card Grid Wrapper margins (for card.tscn)
	var grid_wrapper = %GameScreen.find_child("GridWrapper", true, false)
	if grid_wrapper and grid_wrapper is MarginContainer:
		grid_wrapper.add_theme_constant_override("margin_left", 20)
		grid_wrapper.add_theme_constant_override("margin_right", 20)
		grid_wrapper.add_theme_constant_override("margin_bottom", 40)
			
	# Adjust Header controls size and labels
	if %MenuBtn:
		if is_phone:
			%MenuBtn.text = "← 戻る"
			%MenuBtn.custom_minimum_size = Vector2(80, 40)
		else:
			%MenuBtn.text = "← スタート画面に戻る"
			%MenuBtn.custom_minimum_size = Vector2(120, 35)
			
	if %RestartBtn:
		if is_phone:
			%RestartBtn.text = "リセット"
			%RestartBtn.custom_minimum_size = Vector2(70, 40)
		else:
			%RestartBtn.text = "最初から"
			%RestartBtn.custom_minimum_size = Vector2(100, 35)
			
	if %TurnsPanel:
		if is_phone:
			%TurnsPanel.custom_minimum_size = Vector2(85, 0)
		else:
			%TurnsPanel.custom_minimum_size = Vector2(120, 0)
			
	if %PairsPanel:
		if is_phone:
			%PairsPanel.custom_minimum_size = Vector2(95, 0)
		else:
			%PairsPanel.custom_minimum_size = Vector2(140, 0)
			
	# Dynamic Text Formatting for turns/pairs
	_update_stats_labels_text()

	# Adjust Grid aspect ratio container
	update_aspect_ratio()
			
	# Adjust separations of Grid
	if %CardGrid:
		if is_phone:
			%CardGrid.add_theme_constant_override("h_separation", 6)
			%CardGrid.add_theme_constant_override("v_separation", 6)
		else:
			%CardGrid.add_theme_constant_override("h_separation", 12)
			%CardGrid.add_theme_constant_override("v_separation", 12)
			
	# Adjust Match Dialog layout
	var match_dialog_vbox = %MatchDialog.get_node_or_null("Center/VBox")
	var dialog_image = %DialogImage
	if match_dialog_vbox:
		var target_w = 480 if is_phone else 700
		match_dialog_vbox.custom_minimum_size = Vector2(target_w, 0)
		
		if dialog_image:
			var img_w = target_w - 6 # Subtract left/right borders (3px + 3px)
			var img_h = int(img_w * (9.0 / 16.0))
			dialog_image.custom_minimum_size = Vector2(img_w, img_h)
			
	# Adjust multiplayer game content box container if it exists
	var game_content_box = %GameScreen.find_child("GameContentHBox", true, false)
	var scroll_node = scoreboard_scroll if scoreboard_scroll else %GameScreen.find_child("ScoreboardScroll", true, false)
	
	if game_content_box and game_content_box is BoxContainer:
		game_content_box.vertical = is_phone
		if grid_wrapper and scroll_node:
			if is_phone:
				# On phone: grid on top, scoreboard at the bottom
				game_content_box.move_child(grid_wrapper, 0)
				game_content_box.move_child(scroll_node, 1)
				game_content_box.add_theme_constant_override("separation", 10)
			else:
				# On desktop: scoreboard on left, grid on right
				game_content_box.move_child(scroll_node, 0)
				game_content_box.move_child(grid_wrapper, 1)
				game_content_box.add_theme_constant_override("separation", 20)
		
	if scroll_node:
		scroll_node.visible = is_multiplayer_mode
		if ingame_scoreboard:
			ingame_scoreboard.visible = is_multiplayer_mode
		if is_phone:
			# Horizontal swipeable player list at the bottom on phone
			scroll_node.custom_minimum_size = Vector2(0, 80)
			scroll_node.size_flags_vertical = Control.SIZE_SHRINK_END
			scroll_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			scroll_node.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
			scroll_node.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			if ingame_scoreboard:
				ingame_scoreboard.vertical = false
				ingame_scoreboard.alignment = BoxContainer.ALIGNMENT_BEGIN
				ingame_scoreboard.add_theme_constant_override("separation", 10)
		else:
			# Vertical player list on the left on desktop
			scroll_node.custom_minimum_size = Vector2(220, 0)
			scroll_node.size_flags_vertical = Control.SIZE_EXPAND_FILL
			scroll_node.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			scroll_node.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			scroll_node.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
			if ingame_scoreboard:
				ingame_scoreboard.vertical = true
				ingame_scoreboard.alignment = BoxContainer.ALIGNMENT_CENTER
				ingame_scoreboard.add_theme_constant_override("separation", 10)
				
	# Adjust VictoryButtons layout (VBox on phone, HBox on desktop)
	var victory_buttons = %VictoryScreen.find_child("VictoryButtons", true, false)
	if victory_buttons and victory_buttons is BoxContainer:
		victory_buttons.vertical = is_phone
		if is_phone:
			victory_buttons.add_theme_constant_override("separation", 12)
		else:
			victory_buttons.add_theme_constant_override("separation", 20)
			
	# Adjust VictoryScreen layout dynamically
	var victory_vbox = %VictoryScreen.find_child("VBox", true, false)
	if victory_vbox:
		if is_phone:
			victory_vbox.custom_minimum_size = Vector2(340, 0)
		else:
			victory_vbox.custom_minimum_size = Vector2(700, 0)
			
	var victory_split = %VictoryScreen.find_child("VictorySplit", true, false)
	if victory_split and victory_split is BoxContainer:
		victory_split.vertical = is_phone
		if is_phone:
			victory_split.add_theme_constant_override("separation", 15)
		else:
			victory_split.add_theme_constant_override("separation", 30)
			
	var victory_image = %VictoryScreen.find_child("VictoryImage", true, false)
	if victory_image:
		if is_phone:
			victory_image.custom_minimum_size = Vector2(280, 210)
		else:
			victory_image.custom_minimum_size = Vector2(400, 300)
	
func _on_viewport_size_changed():
	adjust_layout_for_device()
	
	# Update ResolutionBtn drop-down text display to match current phone/desktop orientation
	if %ResolutionBtn:
		var current_selected = %ResolutionBtn.selected
		%ResolutionBtn.clear()
		for res_name in RESOLUTION_NAMES:
			%ResolutionBtn.add_item(res_name)
		if current_selected >= 0 and current_selected < RESOLUTION_NAMES.size():
			%ResolutionBtn.select(current_selected)
	
	# Refresh custom minimum sizes of existing cards on dynamic resize
	if %CardGrid:
		%CardGrid.columns = get_grid_columns()
		var is_phone = isSmartPhone()
		if is_phone:
			%CardGrid.add_theme_constant_override("h_separation", 6)
			%CardGrid.add_theme_constant_override("v_separation", 6)
		else:
			%CardGrid.add_theme_constant_override("h_separation", 12)
			%CardGrid.add_theme_constant_override("v_separation", 12)
			
		for card in %CardGrid.get_children():
			card.custom_minimum_size = Vector2.ZERO
			
	update_aspect_ratio()


func update_aspect_ratio():
	var aspect = %Aspect
	if not aspect:
		return
		
	var cols = get_grid_columns()
	if %CardGrid:
		%CardGrid.columns = cols
		
	var total_cards = current_board_cards.size()
	if total_cards == 0:
		total_cards = total_pairs * 2
	if total_cards == 0:
		total_cards = %CardGrid.get_child_count() if %CardGrid else 0
	if total_cards == 0:
		total_cards = 12
		
	var rows = ceil(float(total_cards) / float(cols))
	if rows <= 0:
		rows = 1
		
	# Standard card aspect ratio: 16:9 horizontal
	var card_aspect = 16.0 / 9.0
	var target_ratio = (float(cols) / float(rows)) * card_aspect
	aspect.ratio = target_ratio
	aspect.custom_minimum_size = Vector2.ZERO


func get_grid_columns() -> int:
	var num_cards = total_pairs * 2
	if isSmartPhone():
		if num_cards <= 20:
			return 2 # 4 columns on mobile (14 cards: 4x4, 16 cards: 4x4, 20 cards: 4x5)
		elif num_cards <= 30:
			return 3 # 7x2 grid
		else:
			return 4
	else:
		# Desktop / Landscape layout (widescreen)
		if num_cards <= 8:
			return 2 # 4x2 grid
		elif num_cards <= 16:
			return 4 # 7x2 grid
		elif num_cards <= 42:
			return 6 # 6x4 grid
		else:
			return 8


func get_multiplayer_difficulty_pairs(num_players: int) -> Array:
	var clamped_players = clamp(num_players, 2, 6)
	var base_normal = 8 + (clamped_players - 2) * 3
	return [
		base_normal - 2,
		base_normal - 1,
		base_normal,
		base_normal + 1,
		base_normal + 2
	]

func _get_lobby_difficulty_text(slider_val: int, num_players: int) -> String:
	var pairs_list = get_multiplayer_difficulty_pairs(num_players)
	var _pairs = pairs_list[slider_val]
	var _name = DIFFICULTY_NAMES[slider_val]
	return "%s %d枚" % [_name, _pairs * 2]

func _on_lobby_difficulty_slider_changed(value: float):
	if not OnlineManager.is_host:
		return
	var idx = int(value)
	var num_players = OnlineManager.players.size()
	var pairs_list = get_multiplayer_difficulty_pairs(num_players)
	grid_size = pairs_list[idx]
	lobby_difficulty_value_label.text = _get_lobby_difficulty_text(idx, num_players)
	OnlineManager.send_difficulty_update(grid_size)
	if has_node("/root/SFX"):
		get_node("/root/SFX").play_click()

func _on_lobby_difficulty_updated(new_grid_size: int):
	grid_size = new_grid_size
	_update_lobby_difficulty_ui()

func _update_lobby_difficulty_ui():
	if not lobby_difficulty_slider or not lobby_difficulty_value_label:
		return
		
	var num_players = OnlineManager.players.size()
	var pairs_list = get_multiplayer_difficulty_pairs(num_players)
	
	lobby_difficulty_slider.editable = OnlineManager.is_host
	
	if OnlineManager.is_host:
		var idx = int(lobby_difficulty_slider.value)
		grid_size = pairs_list[idx]
		lobby_difficulty_value_label.text = _get_lobby_difficulty_text(idx, num_players)
		OnlineManager.send_difficulty_update(grid_size)
	else:
		var idx = pairs_list.find(grid_size)
		if idx != -1:
			lobby_difficulty_slider.value = idx
			lobby_difficulty_value_label.text = _get_lobby_difficulty_text(idx, num_players)
		else:
			# Fallback if host grid_size hasn't synced yet or is not in list
			# Default to normal (index 2)
			lobby_difficulty_slider.value = 2
			grid_size = pairs_list[2]
			lobby_difficulty_value_label.text = _get_lobby_difficulty_text(2, num_players)


# ==========================================
# TITLE SCREEN CARD LAYOUT & LOGIC
# ==========================================

func setup_title_cards():
	# Hide default title labels
	if %Title:
		%Title.visible = false
	var vbox = %MenuScreen.get_node("VBox")
	if vbox:
		var subtitle = vbox.get_node_or_null("Subtitle")
		if subtitle:
			subtitle.visible = false
		var spacer = vbox.get_node_or_null("Spacer")
		if spacer:
			spacer.visible = false
			
	var title_container = VBoxContainer.new()
	title_container.name = "TitleCardContainer"
	title_container.alignment = BoxContainer.ALIGNMENT_CENTER
	title_container.add_theme_constant_override("separation", 15)
	
	# Insert at index 0 of VBox (top)
	if vbox:
		vbox.add_child(title_container)
		vbox.move_child(title_container, 0)
		
	var card_scene = load("res://card.tscn")
	
	# Row 1: "RKMusic"
	var row1 = HBoxContainer.new()
	row1.alignment = BoxContainer.ALIGNMENT_CENTER
	row1.add_theme_constant_override("separation", 0)
	title_container.add_child(row1)
	
	var text_row1 = "RKMusic"
	for i in range(text_row1.length()):
		var char_str = text_row1[i]
		var card = card_scene.instantiate()
		card.custom_minimum_size = Vector2(80, 108)
		card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		card.is_title_card = true
		card.title_char = char_str
		card.clicked.connect(_on_title_card_clicked)
		card.music_stopped.connect(_on_title_card_music_stopped)
		row1.add_child(card)
		
	# Row 2: "神経衰弱" & "非公式"
	var row2 = HBoxContainer.new()
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	row2.add_theme_constant_override("separation", 20)
	title_container.add_child(row2)
	
	# sub row: "神経衰弱"
	var sub_game = HBoxContainer.new()
	sub_game.alignment = BoxContainer.ALIGNMENT_CENTER
	sub_game.add_theme_constant_override("separation", 6)
	row2.add_child(sub_game)
	
	var text_game = "神経衰弱"
	for i in range(text_game.length()):
		var char_str = text_game[i]
		var card = card_scene.instantiate()
		card.custom_minimum_size = Vector2(62, 86)
		card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		card.is_title_card = true
		card.title_char = char_str
		card.clicked.connect(_on_title_card_clicked)
		card.music_stopped.connect(_on_title_card_music_stopped)
		sub_game.add_child(card)
		
	# sub row: "非公式"
	var sub_unofficial = HBoxContainer.new()
	sub_unofficial.alignment = BoxContainer.ALIGNMENT_CENTER
	sub_unofficial.add_theme_constant_override("separation", 4)
	row2.add_child(sub_unofficial)
	
	var text_unofficial = "非公式"
	for i in range(text_unofficial.length()):
		var char_str = text_unofficial[i]
		var card = card_scene.instantiate()
		card.custom_minimum_size = Vector2(55, 73)
		card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		card.is_title_card = true
		card.title_char = char_str
		card.clicked.connect(_on_title_card_clicked)
		card.music_stopped.connect(_on_title_card_music_stopped)
		sub_unofficial.add_child(card)

func _on_title_card_clicked(card_node):
	if card_node.state == card_node.State.STATE_FRONT:
		card_node.stop_audio()
		return
		
	# Stop all other title cards playing
	var title_container = %MenuScreen.find_child("TitleCardContainer", true, false)
	if title_container:
		for child in _get_all_title_cards(title_container):
			if child != card_node and child.state == child.State.STATE_FRONT:
				child.stop_audio()
				child.flip_to_back()
					
	# Pick a random song
	var valid_songs = get_valid_songs()
	if not valid_songs.is_empty():
		var random_song = valid_songs.pick_random()
		var song_id = random_song["song_id"]
		var cuts = random_song["cuts"]
		if not cuts.is_empty():
			var cut = cuts.pick_random()
			var file_name = cut if cut is String else cut.get("file", "")
			var offset = 0.0 if cut is String else cut.get("volume_db_offset", 0.0)
			
			card_node.song_id = song_id
			card_node.sound_file = file_name
			card_node.volume_db_offset = offset
			card_node.audio_stream = null
			
	card_node.flip_to_front()

func _on_title_card_music_stopped(card_node):
	if card_node.state == card_node.State.STATE_FRONT:
		card_node.flip_to_back()

func _get_all_title_cards(container: Node) -> Array:
	var cards = []
	var queue = [container]
	while not queue.is_empty():
		var current = queue.pop_front()
		for child in current.get_children():
			if child.has_method("flip_to_back"): # Cardコンポーネントの特徴
				cards.append(child)
			elif child.get_child_count() > 0:
				queue.push_back(child)
	return cards
