extends Node

# Op codes for multiplayer matches
const OP_UPDATE_PLAYER = 1 # Sync name, pin emoji
const OP_GAME_START = 2 # Host starts the game
const OP_CARD_FLIP = 3 # Sync card flipped by current player
const OP_CARD_MATCH = 4 # Sync matching cards
const OP_CARD_MISMATCH = 5 # Sync mismatching cards
const OP_CARD_PIN = 6 # Sync card pinning
const OP_DIALOG_CLOSE = 7 # Sync closing matching dialog
const OP_SKIP_TURN = 8 # Sync skipping turn
const OP_REQUEST_GAME_STATE = 9 # Rejoining player requests game state
const OP_SYNC_GAME_STATE = 10 # Active player sends game state
const OP_REJECT_PLAYER = 11 # Reject unauthorized player joining during play
const OP_DIFFICULTY_UPDATE = 12 # Sync difficulty in lobby
const OP_ROOM_DISSOLVED = 13 # Host dissolved lobby
const OP_LOBBY_SYNC = 14 # Full lobby state sync from host
const OP_REQUEST_LOBBY_SYNC = 15 # Client requests full lobby sync
const OP_ROOM_STATUS = 16 # Sync room status ("matching" / "playing")
const MAX_PLAYERS = 6

const ROOM_STATUS_MATCHING: String = "matching"
const ROOM_STATUS_PLAYING: String = "playing"

# Server configuration
const SERVER_HOST: String = "os3-384-25291.vs.sakura.ne.jp"
const SERVER_PORT: int = 443
const SERVER_SCHEME: String = "https"
const SERVER_KEY: String = "defaultkey"

# Signals
signal connection_status_changed(status_text: String, is_success: bool)
signal match_joined(match_id: String)
signal player_list_updated()
signal lobby_synced()
signal lobby_difficulty_updated(grid_size: int)
signal game_started(grid_size: int, cards: Array, turn_order: Array, first_turn_idx: int)
signal room_status_changed(new_status: String)
signal card_flipped_received(card_idx: int)
signal card_match_received(first_idx: int, second_idx: int, song_id: String)
signal card_mismatch_received(first_idx: int, second_idx: int)
signal card_pin_received(card_idx: int, player_session_id: String, pin_emoji: String, is_pinned: bool)
signal dialog_close_received()
signal match_left()
signal connection_lost()
signal reconnected()
signal turn_changed(current_player_id: String)
signal sync_game_state_received(state_data: Dictionary)
signal player_session_id_changed(old_id: String, new_id: String)
signal match_rejected(reason: String)

var client: NakamaClient = null
var session: NakamaSession = null
var socket: NakamaSocket = null

var is_multiplayer: bool = false
var match_id: String = ""
var room_code: String = ""
var my_session_id: String = ""
var is_reconnecting: bool = false
var is_host: bool = false
var is_private_match: bool = false
var is_lobby_syncing: bool = false
var current_difficulty_grid_size: int = 4
var room_status: String = ROOM_STATUS_MATCHING
var current_game_start_data: Dictionary = {}

var allowed_user_ids: Array = []

# Dictionary of player_session_id -> { "session_id": String, "user_id": String, "name": String, "pin": String, "is_host": bool, "online": bool, "is_synced": bool }
var players: Dictionary = {}
var host_session_id: String = ""

# Game state
var turn_order: Array = [] # List of player session_ids
var current_turn_index: int = 0
var scores: Dictionary = {} # player_session_id -> score (number of matched pairs)

var my_display_name: String = ""
var my_pin: String = "res://assets/icons/pin.svg"

func _upsert_player(session_id: String, user_id: String, player_name: String, pin: String, is_player_host: bool, online: bool = true, is_synced: bool = true) -> bool:
	if session_id == "":
		return false
		
	var existing = players.get(session_id, null)
	var final_name = player_name
	var final_pin = pin
	var final_is_host = is_player_host
	var final_synced = is_synced
	var final_user_id = user_id
	
	if existing != null:
		if final_user_id == "":
			final_user_id = existing.get("user_id", "")
		if existing.get("is_synced", false) and not is_synced:
			final_name = existing.get("name", final_name)
			final_pin = existing.get("pin", final_pin)
			final_is_host = existing.get("is_host", final_is_host)
			final_synced = true
			
	players[session_id] = {
		"session_id": session_id,
		"user_id": final_user_id,
		"name": final_name,
		"pin": final_pin,
		"is_host": final_is_host,
		"online": online,
		"is_synced": final_synced
	}
	
	if final_is_host:
		host_session_id = session_id
		
	return true

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Generate a random default name
	randomize()
	my_display_name = "Player_" + str(randi() % 9000 + 1000)

var cached_device_id: String = ""

func get_device_id() -> String:
	if cached_device_id != "":
		return cached_device_id
		
	var path = "user://device_uuid.txt"
	var id = ""
	if FileAccess.file_exists(path):
		var _file = FileAccess.open(path, FileAccess.READ)
		if _file:
			id = _file.get_line().strip_edges()
			_file.close()
	
	if id == "":
		var chars = "abcdefghijklmnopqrstuvwxyz0123456789"
		for i in range(16):
			id += chars[randi() % chars.length()]
		var file = FileAccess.open(path, FileAccess.WRITE)
		if file:
			file.store_line(id)
			file.close()
			
	if OS.is_debug_build():
		id = id + "_" + str(OS.get_process_id())
		
	cached_device_id = id
	return id

# Connect to Nakama Server
func connect_to_nakama() -> bool:
	if session != null and socket != null:
		return true # Already connected
		
	connection_status_changed.emit("Nakamaに接続中...", true)
	
	# Sakura VPS Nakama server (HTTPS / WSS)
	# var host = "127.0.0.1"
	# var port = 7350
	# var scheme = "http"
	var host = SERVER_HOST
	var port = SERVER_PORT
	var server_key = SERVER_KEY
	var scheme = SERVER_SCHEME
	
	client = Nakama.create_client(server_key, host, port, scheme)
	
	var device_id = get_device_id()
	
	# Authenticate device
	var auth_result = await client.authenticate_device_async(device_id, my_display_name)
	if auth_result.is_exception():
		print("Nakama Authentication failed: ", auth_result.get_exception().message)
		connection_status_changed.emit("認証に失敗しました", false)
		return false
		
	session = auth_result
	
	# Create socket
	socket = Nakama.create_socket_from(client)
	var connect_result = await socket.connect_async(session)
	if connect_result.is_exception():
		print("Nakama Socket connection failed: ", connect_result.get_exception().message)
		connection_status_changed.emit("サーバー接続に失敗しました", false)
		return false
		
	# Connect signals
	socket.received_match_presence.connect(_on_match_presence)
	socket.received_match_state.connect(_on_match_state)
	socket.closed.connect(_on_socket_closed)
	
	my_session_id = session.user_id
	
	connection_status_changed.emit("サーバーに接続しました", true)
	return true

func _on_socket_closed():
	session = null
	socket = null
	if match_id != "":
		is_reconnecting = true
		connection_lost.emit()
		_attempt_reconnect()
	else:
		leave_current_match()
		connection_status_changed.emit("切断されました", false)

func _attempt_reconnect():
	connection_status_changed.emit("接続が切れました。再接続しています...", false)
	var attempts = 0
	var max_attempts = 10
	var delay = 2.0
	
	var rejoin_match_id = match_id
	
	while is_reconnecting and rejoin_match_id != "":
		attempts += 1
		print("Attempting to reconnect to Nakama, attempt ", attempts)
		var connected = await connect_to_nakama()
		if connected:
			var match_result = await socket.join_match_async(rejoin_match_id)
			if not match_result.is_exception():
				var nakama_match = match_result
				my_session_id = nakama_match.self_user.session_id
				match_id = nakama_match.match_id
				is_reconnecting = false
				reconnected.emit()
				
				# Request game state update from active players
				send_request_game_state()
				return
			else:
				print("Failed to rejoin match: ", match_result.get_exception().message)
				if socket.closed.is_connected(_on_socket_closed):
					socket.closed.disconnect(_on_socket_closed)
				socket.close()
				socket = null
				session = null
		
		if attempts >= max_attempts:
			break
			
		await get_tree().create_timer(delay).timeout
	
	is_reconnecting = false
	leave_current_match()

# Create Match (Room)
func create_room(is_private: bool = false) -> bool:
	var connected = await connect_to_nakama()
	if not connected:
		return false
		
	var match_result = await socket.create_match_async()
	if match_result.is_exception():
		print("Failed to create match: ", match_result.get_exception().message)
		return false
		
	var nakama_match = match_result
	match_id = nakama_match.match_id
	
	# Fetch existing room codes to prevent duplicate/collision
	var active_codes = []
	var list_result = await client.list_storage_objects_async(session, "room_mappings", "", 100)
	if not list_result.is_exception():
		for obj in list_result.objects:
			active_codes.append(obj.key.to_upper())
			
	var generated_code = _generate_room_code()
	var attempts = 0
	while active_codes.has(generated_code.to_upper()) and attempts < 10:
		generated_code = _generate_room_code()
		attempts += 1
		
	room_code = generated_code
	is_multiplayer = true
	is_host = true
	is_private_match = is_private
	
	my_session_id = nakama_match.self_user.session_id
	host_session_id = my_session_id
	
	players.clear()
	_upsert_player(my_session_id, nakama_match.self_user.user_id, my_display_name, my_pin, true, true, true)
	
	scores.clear()
	scores[my_session_id] = 0
	turn_order.clear()
	is_lobby_syncing = false
	
	# If public, write to public_rooms collection in storage so others can search it
	if not is_private_match:
		var room_data = {
			"match_id": match_id,
			"room_code": room_code,
			"host_name": my_display_name,
			"created_at": Time.get_unix_time_from_system()
		}
		var obj = NakamaWriteStorageObject.new(
			"public_rooms",
			match_id,
			2, # Public Read
			1, # Owner Write
			JSON.stringify(room_data),
			""
		)
		var write_result = await client.write_storage_objects_async(session, [obj])
		if write_result.is_exception():
			print("Failed to register public room in storage: ", write_result.get_exception().message)
			
	# Always write the 6-character room code mapping to room_mappings collection so others can resolve it
	var mapping_data = {
		"match_id": match_id,
		"created_at": Time.get_unix_time_from_system()
	}
	var mapping_obj = NakamaWriteStorageObject.new(
		"room_mappings",
		room_code,
		2, # Public Read
		1, # Owner Write
		JSON.stringify(mapping_data),
		""
	)
	var mapping_write_result = await client.write_storage_objects_async(session, [mapping_obj])
	if mapping_write_result.is_exception():
		print("Failed to register room code mapping in storage: ", mapping_write_result.get_exception().message)
	
	match_joined.emit(match_id)
	player_list_updated.emit()
	return true

# Join Match (Room)
func join_room(p_match_id: String, p_room_code: String = "") -> bool:
	var connected = await connect_to_nakama()
	if not connected:
		return false
		
	p_match_id = p_match_id.strip_edges()
	p_room_code = p_room_code.strip_edges()
	
	var target_match_id = p_match_id
	var resolved_room_code = p_room_code
	
	if p_match_id.length() <= 8:
		# Resolve room code (e.g. 4-digit numeric code) to actual match_id
		var storage_result = await client.list_storage_objects_async(session, "room_mappings", "", 100)
		if storage_result.is_exception():
			print("Failed to list room mappings: ", storage_result.get_exception().message)
			return false
			
		var found = false
		for obj in storage_result.objects:
			if obj.key.to_upper() == p_match_id.to_upper():
				var data = JSON.parse_string(obj.value)
				if data is Dictionary and data.has("match_id"):
					target_match_id = data["match_id"]
					resolved_room_code = obj.key.to_upper()
					found = true
					break
		if not found:
			print("Room code not found: ", p_match_id)
			return false
	elif resolved_room_code == "":
		# Direct match_id join, try to reverse-lookup the room_code for display purposes
		var storage_result = await client.list_storage_objects_async(session, "room_mappings", "", 100)
		if not storage_result.is_exception():
			for obj in storage_result.objects:
				var data = JSON.parse_string(obj.value)
				if data is Dictionary and data.get("match_id", "") == p_match_id:
					resolved_room_code = obj.key.to_upper()
					break
	
	var match_result = await socket.join_match_async(target_match_id)
	if match_result.is_exception():
		print("Failed to join match: ", match_result.get_exception().message)
		return false
		
	var nakama_match = match_result
	
	# Check if room is already full (max 6 players)
	if nakama_match.presences.size() >= MAX_PLAYERS:
		print("Cannot join match: Room is full (already has %d players, max %d)." % [nakama_match.presences.size(), MAX_PLAYERS])
		socket.leave_match_async(nakama_match.match_id)
		match_rejected.emit("この部屋は満員のため参加できません。")
		return false
		
	match_id = nakama_match.match_id
	room_code = resolved_room_code
	is_multiplayer = true
	is_host = false
	
	my_session_id = nakama_match.self_user.session_id
	
	players.clear()
	scores.clear()
	turn_order.clear()
	
	# Register self
	_upsert_player(my_session_id, nakama_match.self_user.user_id, my_display_name, my_pin, false, true, true)
	scores[my_session_id] = 0
	
	var other_count = 0
	# Register already existing players in the match as placeholder until synced
	for presence in nakama_match.presences:
		if presence.session_id == my_session_id:
			continue
		_upsert_player(presence.session_id, presence.user_id, presence.username if presence.username != "" else "Player", "res://assets/icons/pin.svg", false, true, false)
		scores[presence.session_id] = 0
		other_count += 1
		
	is_lobby_syncing = (other_count > 0)
	
	# Send own player state and request all players in room to report their status
	send_player_update()
	send_request_lobby_sync()
	
	# Retry requesting sync if still waiting after 0.5s
	if is_lobby_syncing:
		get_tree().create_timer(0.5).timeout.connect(func():
			if is_multiplayer and is_lobby_syncing:
				print("Retrying sync request to ensure all players report their status")
				send_request_lobby_sync()
		)
	
	match_joined.emit(match_id)
	player_list_updated.emit()
	
	# Request game state sync in case the match has already started
	send_request_game_state()
	return true

func leave_current_match():
	if match_id != "" and socket != null:
		# If it was a public room, delete its storage object
		if is_host and not is_private_match and session != null:
			var obj_id = NakamaStorageObjectId.new(
				"public_rooms",
				match_id,
				session.user_id,
				""
			)
			client.delete_storage_objects_async(session, [obj_id])
			
		# Delete the room code mapping if we are the host
		if is_host and room_code != "" and session != null:
			var mapping_obj_id = NakamaStorageObjectId.new(
				"room_mappings",
				room_code,
				session.user_id,
				""
			)
			client.delete_storage_objects_async(session, [mapping_obj_id])
			
		socket.leave_match_async(match_id)
	match_id = ""
	room_code = ""
	is_multiplayer = false
	is_host = false
	is_private_match = false
	is_lobby_syncing = false
	host_session_id = ""
	players.clear()
	scores.clear()
	turn_order.clear()
	match_left.emit()

# Send player name/pin update
func send_player_update():
	if match_id == "" or socket == null:
		return
		
	var data = {
		"name": my_display_name,
		"pin": my_pin,
		"is_host": is_host,
		"user_id": session.user_id if session != null else ""
	}
	
	if players.has(my_session_id):
		players[my_session_id]["name"] = my_display_name
		players[my_session_id]["pin"] = my_pin
		players[my_session_id]["is_host"] = is_host
		players[my_session_id]["is_synced"] = true
		
	socket.send_match_state_async(match_id, OP_UPDATE_PLAYER, JSON.stringify(data))
	
	# If we are host and it is a public match, update the host name in public storage
	if is_host and not is_private_match and session != null:
		var room_data = {
			"match_id": match_id,
			"host_name": my_display_name,
			"created_at": Time.get_unix_time_from_system()
		}
		var obj = NakamaWriteStorageObject.new(
			"public_rooms",
			match_id,
			2, # Public Read
			1, # Owner Write
			JSON.stringify(room_data),
			""
		)
		client.write_storage_objects_async(session, [obj])
		
	player_list_updated.emit()

# Send game start from host
func send_game_start(grid_size: int, cards: Array, start_turn_order: Array, first_turn_idx: int):
	if not is_host or match_id == "" or socket == null:
		return
		
	# If public, delete from public rooms storage so others can't see it in public search list
	if not is_private_match and session != null:
		var obj_id = NakamaStorageObjectId.new(
			"public_rooms",
			match_id,
			session.user_id,
			""
		)
		client.delete_storage_objects_async(session, [obj_id])
		
	allowed_user_ids.clear()
	for pid in players:
		var uid = players[pid].get("user_id", "")
		if uid != "":
			allowed_user_ids.append(uid)
		
	var first_turn_player_id = start_turn_order[first_turn_idx] if first_turn_idx < start_turn_order.size() else ""
	var first_turn_player_name = players.get(first_turn_player_id, {}).get("name", "Player")
	
	var data = {
		"status": ROOM_STATUS_PLAYING,
		"grid_size": grid_size,
		"cards": cards,
		"turn_order": start_turn_order,
		"first_turn_idx": first_turn_idx,
		"first_turn_player_id": first_turn_player_id,
		"first_turn_player_name": first_turn_player_name,
		"current_turn_player_id": first_turn_player_id,
		"allowed_user_ids": allowed_user_ids
	}
	
	room_status = ROOM_STATUS_PLAYING
	current_game_start_data = data
	turn_order = start_turn_order
	current_turn_index = first_turn_idx
	for pid in players:
		scores[pid] = 0
		
	print("Host sending OP_GAME_START to match: ", match_id, " (First turn: ", first_turn_player_name, ")")
	socket.send_match_state_async(match_id, OP_GAME_START, JSON.stringify(data))
	socket.send_match_state_async(match_id, OP_ROOM_STATUS, JSON.stringify({
		"status": ROOM_STATUS_PLAYING,
		"game_start_data": data,
		"first_turn_player_id": first_turn_player_id,
		"first_turn_player_name": first_turn_player_name,
		"current_turn_player_id": first_turn_player_id
	}))
	room_status_changed.emit(ROOM_STATUS_PLAYING)
	game_started.emit(grid_size, cards, turn_order, current_turn_index)
	turn_changed.emit(first_turn_player_id)
	player_list_updated.emit()

func send_room_status(new_status: String):
	if match_id == "" or socket == null or not is_host:
		return
	room_status = new_status
	var data = {
		"status": new_status,
		"game_start_data": current_game_start_data if new_status == ROOM_STATUS_PLAYING else {}
	}
	socket.send_match_state_async(match_id, OP_ROOM_STATUS, JSON.stringify(data))
	room_status_changed.emit(new_status)

func send_card_flip(card_idx: int):
	if match_id == "" or socket == null:
		return
	var data = {
		"card_idx": card_idx
	}
	socket.send_match_state_async(match_id, OP_CARD_FLIP, JSON.stringify(data))

# Send card match success
func send_card_match(first_idx: int, second_idx: int, song_id: String):
	if match_id == "" or socket == null:
		return
	var data = {
		"first_idx": first_idx,
		"second_idx": second_idx,
		"song_id": song_id
	}
	if scores.has(my_session_id):
		scores[my_session_id] += 1
		player_list_updated.emit()
	socket.send_match_state_async(match_id, OP_CARD_MATCH, JSON.stringify(data))

# Send card mismatch failure
func send_card_mismatch(first_idx: int, second_idx: int):
	if match_id == "" or socket == null:
		return
	var data = {
		"first_idx": first_idx,
		"second_idx": second_idx
	}
	socket.send_match_state_async(match_id, OP_CARD_MISMATCH, JSON.stringify(data))

# Send pin toggled
func send_card_pin(card_idx: int, pin_emoji: String, is_pinned: bool):
	if match_id == "" or socket == null:
		return
	var data = {
		"card_idx": card_idx,
		"pin_emoji": pin_emoji,
		"is_pinned": is_pinned
	}
	socket.send_match_state_async(match_id, OP_CARD_PIN, JSON.stringify(data))

# Send close match dialog
func send_dialog_close():
	if match_id == "" or socket == null:
		return
	socket.send_match_state_async(match_id, OP_DIALOG_CLOSE, "{}")

# Handle Presence changes (Join / Leave)
# Handle Presence changes (Join / Leave)
func _on_match_presence(p_presence: NakamaRTAPI.MatchPresenceEvent):
	var changed = false
	
	for presence in p_presence.leaves:
		if host_session_id != "" and presence.session_id == host_session_id and not is_host:
			if turn_order.is_empty():
				print("Detected host presence leave event. Delaying dissolution check...")
				_handle_possible_host_leave()
				continue
				
		if players.has(presence.session_id):
			if turn_order.size() > 0 or room_status == ROOM_STATUS_PLAYING: # Game is in progress!
				players[presence.session_id]["online"] = false
				changed = true
				
				# Skip turn if the offline player is currently the turn player
				if should_i_respond_to_sync() and get_current_turn_player_id() == presence.session_id:
					_start_skip_turn_timer(presence.session_id)
			else:
				# Lobby phase, just remove them
				players.erase(presence.session_id)
				scores.erase(presence.session_id)
				changed = true
				if turn_order.has(presence.session_id):
					var idx = turn_order.find(presence.session_id)
					turn_order.remove_at(idx)
					if turn_order.size() > 0:
						current_turn_index = current_turn_index % turn_order.size()
					else:
						current_turn_index = 0
			
	for presence in p_presence.joins:
		# Never process self join
		if presence.session_id == my_session_id:
			continue
			
		# Check if this player session is already known
		if players.has(presence.session_id):
			players[presence.session_id]["online"] = true
			changed = true
			continue

		# If the game is in progress, check if this join is allowed
		if turn_order.size() > 0 or room_status == ROOM_STATUS_PLAYING:
			var is_allowed = turn_order.has(presence.session_id) or allowed_user_ids.has(presence.user_id)
			if not is_allowed:
				print("Rejecting unauthorized player ", presence.session_id, " from ongoing game.")
				if is_host:
					send_reject_player(presence.session_id, presence.user_id, "この部屋はプレイ中のため参加できません。")
				continue

		# Reject new players if the lobby is already full (max 6 players)
		if players.size() >= MAX_PLAYERS:
			print("Rejecting extra player ", presence.session_id, " - Lobby/Room is full (max ", MAX_PLAYERS, " players).")
			if is_host:
				send_reject_player(presence.session_id, presence.user_id, "この部屋は満員のため参加できません。")
			continue
			
		# Accept new player into lobby as placeholder
		_upsert_player(presence.session_id, presence.user_id, presence.username if presence.username != "" else "Player", "res://assets/icons/pin.svg", false, true, false)
		scores[presence.session_id] = 0
		changed = true

	if changed:
		player_list_updated.emit()
		if p_presence.joins.size() > 0:
			if is_host:
				send_lobby_sync()
			send_player_update()

func _start_skip_turn_timer(pid: String):
	await get_tree().create_timer(5.0).timeout
	print("_start_skip_turn_timer 00  ");
	if players.has(pid) and not players[pid].get("online", true):
		if get_current_turn_player_id() == pid:
			print("_start_skip_turn_timer 11");
			print("Player ", pid, " is still offline. Skipping turn.")
			send_skip_turn()

func _handle_possible_host_leave():
	if room_status == ROOM_STATUS_PLAYING or not turn_order.is_empty():
		return
	await get_tree().create_timer(3.0).timeout
	if match_id == "" or is_host or room_status == ROOM_STATUS_PLAYING or not turn_order.is_empty():
		return
	var host_present = false
	if host_session_id != "" and players.has(host_session_id):
		if players[host_session_id].get("online", true):
			host_present = true
	if not host_present:
		print("Host did not return to matching room. Dissolving room.")
		leave_current_match()
		match_rejected.emit("ホストが退室したため、部屋が解散されました。")


# Handle Match State messages
func _on_match_state(p_match_state: NakamaRTAPI.MatchData):
	var data_str = p_match_state.data
	var parsed = JSON.parse_string(data_str)
	var op_code = p_match_state.op_code
	var sender_session_id = p_match_state.presence.session_id if p_match_state.presence != null else ""
	var sender_user_id = p_match_state.presence.user_id if p_match_state.presence != null else ""
	
	match op_code:
		OP_ROOM_STATUS:
			if parsed is Dictionary:
				var new_status = parsed.get("status", ROOM_STATUS_MATCHING)
				print("Client received OP_ROOM_STATUS: ", new_status)
				room_status = new_status
				if parsed.has("game_start_data") and not parsed["game_start_data"].is_empty():
					current_game_start_data = parsed["game_start_data"]
				room_status_changed.emit(new_status)
				if new_status == ROOM_STATUS_PLAYING and not current_game_start_data.is_empty():
					var g_sz = int(current_game_start_data.get("grid_size", 4))
					var g_cards = current_game_start_data.get("cards", [])
					var g_turns = current_game_start_data.get("turn_order", [])
					var g_first = int(current_game_start_data.get("first_turn_idx", 0))
					turn_order = g_turns
					current_turn_index = g_first
					for pid in players:
						scores[pid] = 0
					game_started.emit(g_sz, g_cards, turn_order, current_turn_index)
					turn_changed.emit(get_current_turn_player_id())
					player_list_updated.emit()
			return

		OP_ROOM_DISSOLVED:
			if not is_host:
				print("Received OP_ROOM_DISSOLVED from host. Dissolving room.")
				leave_current_match()
				match_rejected.emit("ホストが部屋を解散しました。")
			return

		OP_REQUEST_LOBBY_SYNC:
			print("Received sync request from ", sender_session_id, " - reporting own player state")
			# Each player reports their own state upon receiving the sync request
			if sender_session_id != my_session_id:
				send_player_update()
			# Host also sends full lobby sync
			if is_host:
				send_lobby_sync(sender_session_id)

		OP_LOBBY_SYNC:
			if parsed is Dictionary:
				var sync_status = parsed.get("status", "")
				if sync_status != "" and sync_status != room_status:
					room_status = sync_status
					room_status_changed.emit(room_status)
				if sync_status == ROOM_STATUS_PLAYING and parsed.has("game_start_data") and not parsed["game_start_data"].is_empty():
					current_game_start_data = parsed["game_start_data"]
					var g_sz = int(current_game_start_data.get("grid_size", 4))
					var g_cards = current_game_start_data.get("cards", [])
					var g_turns = current_game_start_data.get("turn_order", [])
					var g_first = int(current_game_start_data.get("first_turn_idx", 0))
					turn_order = g_turns
					current_turn_index = g_first
					for pid in players:
						scores[pid] = 0
					game_started.emit(g_sz, g_cards, turn_order, current_turn_index)
					turn_changed.emit(get_current_turn_player_id())
					player_list_updated.emit()
				var synced_players = parsed.get("players", {})
				for pid in synced_players:
					var pdata = synced_players[pid]
					if pdata is Dictionary:
						var is_p_host = pdata.get("is_host", false)
						if pid == my_session_id:
							continue
						_upsert_player(
							pid,
							pdata.get("user_id", ""),
							pdata.get("name", "Player"),
							pdata.get("pin", "res://assets/icons/pin.svg"),
							is_p_host,
							pdata.get("online", true),
							true
						)
				if parsed.has("host_session_id"):
					host_session_id = parsed.get("host_session_id", host_session_id)
				if parsed.has("room_code"):
					var sync_code = str(parsed.get("room_code", "")).strip_edges()
					if sync_code != "":
						room_code = sync_code
				if parsed.has("grid_size"):
					var sz = int(parsed.get("grid_size", 4))
					current_difficulty_grid_size = sz
					lobby_difficulty_updated.emit(sz)
				is_lobby_syncing = false
				lobby_synced.emit()
				player_list_updated.emit()

		OP_DIFFICULTY_UPDATE:
			if parsed is Dictionary:
				var grid_sz = int(parsed.get("grid_size", 6))
				current_difficulty_grid_size = grid_sz
				lobby_difficulty_updated.emit(grid_sz)

		OP_UPDATE_PLAYER:
			if parsed is Dictionary:
				# Never process own update
				if sender_session_id == my_session_id:
					return
					
				var user_id_val = parsed.get("user_id", sender_user_id)
				if user_id_val == "":
					user_id_val = sender_user_id
					
				# If not yet in players:
				if not players.has(sender_session_id):
					if turn_order.size() > 0 or room_status == ROOM_STATUS_PLAYING:
						var is_allowed = turn_order.has(sender_session_id) or allowed_user_ids.has(user_id_val)
						if not is_allowed:
							if is_host:
								send_reject_player(sender_session_id, user_id_val, "この部屋はプレイ中のため参加できません。")
							return
					if players.size() >= MAX_PLAYERS:
						if is_host:
							send_reject_player(sender_session_id, user_id_val, "この部屋は満員のため参加できません。")
						return

				var is_p_host = parsed.get("is_host", false)
				if is_p_host:
					host_session_id = sender_session_id

				_upsert_player(
					sender_session_id,
					user_id_val,
					parsed.get("name", "Player"),
					parsed.get("pin", "res://assets/icons/pin.svg"),
					is_p_host,
					true,
					true
				)
				
				var all_synced = true
				for pid in players:
					if not players[pid].get("is_synced", false):
						all_synced = false
						break
				if all_synced and is_lobby_syncing:
					is_lobby_syncing = false
					lobby_synced.emit()
					
				player_list_updated.emit()

		OP_GAME_START:
			if parsed is Dictionary:
				print("Client received OP_GAME_START!")
				room_status = parsed.get("status", ROOM_STATUS_PLAYING)
				current_game_start_data = parsed
				room_status_changed.emit(room_status)
				var grid_size = int(parsed.get("grid_size", 4))
				var cards = parsed.get("cards", [])
				turn_order = parsed.get("turn_order", [])
				current_turn_index = int(parsed.get("first_turn_idx", 0))
				
				if parsed.has("allowed_user_ids"):
					allowed_user_ids = parsed.get("allowed_user_ids", [])
				else:
					allowed_user_ids.clear()
					for pid in players:
						var uid = players[pid].get("user_id", "")
						if uid != "":
							allowed_user_ids.append(uid)
				
				for pid in players:
					scores[pid] = 0
					
				game_started.emit(grid_size, cards, turn_order, current_turn_index)
				turn_changed.emit(get_current_turn_player_id())
				player_list_updated.emit()

		OP_CARD_FLIP:
			if parsed is Dictionary:
				var card_idx = int(parsed.get("card_idx", -1))
				if card_idx != -1:
					card_flipped_received.emit(card_idx)
					
		OP_CARD_MATCH:
			if parsed is Dictionary:
				var first_idx = int(parsed.get("first_idx", -1))
				var second_idx = int(parsed.get("second_idx", -1))
				var song_id = parsed.get("song_id", "")
				
				if scores.has(sender_session_id):
					scores[sender_session_id] += 1
					
				card_match_received.emit(first_idx, second_idx, song_id)
				player_list_updated.emit()
				
		OP_CARD_MISMATCH:
			if parsed is Dictionary:
				var first_idx = int(parsed.get("first_idx", -1))
				var second_idx = int(parsed.get("second_idx", -1))
				card_mismatch_received.emit(first_idx, second_idx)
				
		OP_CARD_PIN:
			if parsed is Dictionary:
				var card_idx = int(parsed.get("card_idx", -1))
				var pin_emoji = parsed.get("pin_emoji", "res://assets/icons/pin.svg")
				var is_pinned = parsed.get("is_pinned", false)
				card_pin_received.emit(card_idx, sender_session_id, pin_emoji, is_pinned)
				
		OP_DIALOG_CLOSE:
			dialog_close_received.emit()
			
		OP_SKIP_TURN:
			next_turn()
			
		OP_REQUEST_GAME_STATE:
			if should_i_respond_to_sync():
				send_sync_game_state(sender_session_id)
				
		OP_SYNC_GAME_STATE:
			if parsed is Dictionary:
				allowed_user_ids = parsed.get("allowed_user_ids", [])
				sync_game_state_received.emit(parsed)
				
		OP_REJECT_PLAYER:
			# The host is the room creator and must NEVER be kicked by a reject packet
			if is_host:
				return
				
			var target_sid = ""
			var reason = "この部屋は満員のため参加できません。"
			if parsed is Dictionary:
				target_sid = parsed.get("target_session_id", "")
				reason = parsed.get("reason", reason)
			
			# Only leave if explicitly targeted to this client's session ID
			if target_sid != "" and target_sid == my_session_id:
				leave_current_match()
				match_rejected.emit(reason)

func get_current_turn_player_id() -> String:
	if turn_order.size() == 0:
		return ""
	return turn_order[current_turn_index]

func is_my_turn() -> bool:
	if not is_multiplayer:
		return true
	return get_current_turn_player_id() == my_session_id

func next_turn():
	if turn_order.size() == 0:
		return
	current_turn_index = (current_turn_index + 1) % turn_order.size()
	player_list_updated.emit()
	turn_changed.emit(get_current_turn_player_id())

func should_i_respond_to_sync() -> bool:
	if not is_multiplayer or turn_order.is_empty():
		return false
	var online_pids = []
	for pid in turn_order:
		if players.has(pid) and players[pid].get("online", true):
			online_pids.append(pid)
	if online_pids.is_empty():
		return false
	return online_pids[0] == my_session_id

func send_skip_turn():
	print("111");
	if match_id == "" or socket == null:
		return
	print("222");
	if not is_host and not should_i_respond_to_sync():
		return
	print("333");
	socket.send_match_state_async(match_id, OP_SKIP_TURN, "{}")
	next_turn()

func send_request_game_state():
	if match_id == "" or socket == null:
		return
	socket.send_match_state_async(match_id, OP_REQUEST_GAME_STATE, "{}")

func send_sync_game_state(target_session_id: String):
	if match_id == "" or socket == null:
		return
		
	var main_node = get_tree().current_scene
	var cards_data = []
	var matched_indices = []
	var selected_indices = []
	
	if main_node and (main_node.name == "Main" or main_node.has_method("get_current_board_cards")):
		cards_data = main_node.current_board_cards
		var _grid = main_node.get_node("%CardGrid")
		if _grid:
			for i in range(_grid.get_child_count()):
				var card = _grid.get_child(i)
				if card.state == card.State.STATE_MATCHED:
					matched_indices.append(i)
				elif card.state == card.State.STATE_FRONT:
					selected_indices.append(i)
	else:
		var _grid = main_node.find_child("CardGrid", true, false)
		if _grid:
			for i in range(_grid.get_child_count()):
				var card = _grid.get_child(i)
				if card.state == card.State.STATE_MATCHED:
					matched_indices.append(i)
				elif card.state == card.State.STATE_FRONT:
					selected_indices.append(i)
					
	var card_pins = {}
	var grid = main_node.find_child("CardGrid", true, false) if main_node else null
	if grid:
		for i in range(grid.get_child_count()):
			var card = grid.get_child(i)
			if card.active_pins.size() > 0:
				var pins_list = []
				for pid in card.active_pins:
					var pin_node = card.active_pins[pid]
					var pin_str = pin_node.get_meta("pin_emoji") if pin_node.has_meta("pin_emoji") else ""
					pins_list.append({
						"pid": pid,
						"pin": pin_str
					})
				card_pins[str(i)] = pins_list

	var state_data = {
		"grid_size": main_node.grid_size if main_node else 4,
		"cards": cards_data,
		"matched_indices": matched_indices,
		"selected_indices": selected_indices,
		"card_pins": card_pins,
		"turn_order": turn_order,
		"current_turn_idx": current_turn_index,
		"scores": scores,
		"players": players,
		"allowed_user_ids": allowed_user_ids
	}
	
	var target = NakamaRTAPI.UserPresence.new()
	target.session_id = target_session_id
	if players.has(target_session_id):
		target.user_id = players[target_session_id].get("user_id", "")
	
	socket.send_match_state_async(match_id, OP_SYNC_GAME_STATE, JSON.stringify(state_data), [target])

func send_reject_player(target_session_id: String, target_user_id: String = "", reason: String = "この部屋は満員のため参加できません。"):
	if match_id == "" or socket == null or not is_host:
		return
	if target_session_id == "" or target_session_id == my_session_id:
		return
	if target_session_id == host_session_id:
		return
		
	var target = NakamaRTAPI.UserPresence.new()
	target.session_id = target_session_id
	if target_user_id != "":
		target.user_id = target_user_id
	elif players.has(target_session_id):
		target.user_id = players[target_session_id].get("user_id", "")
		
	var data = JSON.stringify({
		"target_session_id": target_session_id,
		"reason": reason
	})
	
	# Only send directly to the specific target presence; NEVER broadcast a reject to the whole room!
	if target.user_id != "":
		socket.send_match_state_async(match_id, OP_REJECT_PLAYER, data, [target])

func send_room_dissolved():
	if match_id == "" or socket == null or not is_host:
		return
	print("Host sending OP_ROOM_DISSOLVED to match: ", match_id)
	socket.send_match_state_async(match_id, OP_ROOM_DISSOLVED, "{}")

func send_request_lobby_sync():
	if match_id == "" or socket == null:
		return
	socket.send_match_state_async(match_id, OP_REQUEST_LOBBY_SYNC, "{}")

func send_lobby_sync(target_session_id: String = ""):
	if match_id == "" or socket == null or not is_host:
		return
	var sync_players = {}
	for pid in players:
		sync_players[pid] = {
			"session_id": pid,
			"user_id": players[pid].get("user_id", ""),
			"name": players[pid].get("name", "Player"),
			"pin": players[pid].get("pin", "res://assets/icons/pin.svg"),
			"is_host": players[pid].get("is_host", false),
			"online": players[pid].get("online", true)
		}
	var data = {
		"status": room_status,
		"players": sync_players,
		"host_session_id": host_session_id,
		"room_code": room_code,
		"grid_size": current_difficulty_grid_size,
		"game_start_data": current_game_start_data if room_status == ROOM_STATUS_PLAYING else {}
	}
	var data_str = JSON.stringify(data)
	if target_session_id != "":
		var target = NakamaRTAPI.UserPresence.new()
		target.session_id = target_session_id
		if players.has(target_session_id):
			target.user_id = players[target_session_id].get("user_id", "")
		if target.user_id != "":
			socket.send_match_state_async(match_id, OP_LOBBY_SYNC, data_str, [target])
			return
	socket.send_match_state_async(match_id, OP_LOBBY_SYNC, data_str)

func send_difficulty_update(grid_sz: int):
	current_difficulty_grid_size = grid_sz
	if match_id == "" or socket == null:
		return
	var data = {
		"grid_size": grid_sz
	}
	socket.send_match_state_async(match_id, OP_DIFFICULTY_UPDATE, JSON.stringify(data))

# Generate a random 4-digit numeric room code (1000-9999)
func _generate_room_code() -> String:
	return str(randi_range(1000, 9999))
