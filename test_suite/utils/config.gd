extends Node

var HOST = "os3-384-25291.vs.sakura.ne.jp"
# var HOST = "127.0.0.1"
var PORT = 443
var SCHEME = "https"
var SERVER_KEY = "defaultkey"

func _ready():
	var f = FileAccess.open("res://settings.json", FileAccess.READ)
	if not f:
		return
	var json = JSON.new()
	var error = json.parse(f.get_as_text())
	var parsed = json.get_data()
	if error != OK or typeof(parsed) != TYPE_DICTIONARY:
		return
	for k in parsed:
		match k:
			"HOST": HOST = parsed[k]
			"PORT": PORT = parsed[k]
			"SCHEME": SCHEME = parsed[k]
			"SERVER_KEY": SERVER_KEY = parsed[k]
