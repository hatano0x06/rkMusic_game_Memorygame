extends Node

var click_sfx: AudioStreamWAV
var match_sfx: AudioStreamWAV
var mismatch_sfx: AudioStreamWAV
var win_sfx: AudioStreamWAV
var warning_sfx: AudioStreamWAV

# We will use this AudioStreamPlayer node to play sounds
var _player: AudioStreamPlayer

func _ready():
	# Generate all the audio files on startup
	click_sfx = generate_sine_wave(800.0, 0.08, 0.25)
	match_sfx = generate_arpeggio([523.25, 659.25, 783.99, 1046.50], 0.1, 0.25) # C5, E5, G5, C6
	mismatch_sfx = generate_buzzer(0.35, 0.25)
	win_sfx = generate_arpeggio([261.63, 329.63, 392.00, 523.25, 659.25, 783.99, 1046.50, 1318.51], 0.12, 0.3)
	warning_sfx = generate_arpeggio([783.99, 1046.50], 0.07, 0.25)

	# Set up player
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_player.bus = "Master"

func play_click():
	_play(click_sfx)

func play_match():
	_play(match_sfx)

func play_mismatch():
	_play(mismatch_sfx)

func play_win():
	_play(win_sfx)

func play_warning():
	_play(warning_sfx)

func _play(stream: AudioStreamWAV):
	if _player.playing:
		_player.stop()
	_player.stream = stream
	_player.play()

# Dynamic WAV Generator Helpers

static func generate_sine_wave(frequency: float, duration: float, volume: float = 0.5) -> AudioStreamWAV:
	var mix_rate = 44100
	var num_samples = int(duration * mix_rate)
	var data = PackedByteArray()
	data.resize(num_samples * 2)
	
	for i in range(num_samples):
		var t = float(i) / mix_rate
		var sample = sin(2.0 * PI * frequency * t)
		var envelope = exp(-6.0 * t / duration) # Smooth quick decay
		var s = sample * envelope * volume
		var sample_val = int(clamp(s, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, sample_val)
		
	var stream = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = mix_rate
	stream.stereo = false
	stream.data = data
	return stream

static func generate_arpeggio(frequencies: Array, note_duration: float, volume: float = 0.5) -> AudioStreamWAV:
	var mix_rate = 44100
	var total_duration = note_duration * frequencies.size()
	var num_samples = int(total_duration * mix_rate)
	var data = PackedByteArray()
	data.resize(num_samples * 2)
	
	for i in range(num_samples):
		var t = float(i) / mix_rate
		var note_idx = int(t / note_duration)
		if note_idx >= frequencies.size():
			note_idx = frequencies.size() - 1
		
		var t_note = t - (note_idx * note_duration)
		var freq = frequencies[note_idx]
		
		var sample = sin(2.0 * PI * freq * t_note)
		var envelope = exp(-3.0 * t_note / note_duration)
		var s = sample * envelope * volume
		var sample_val = int(clamp(s, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, sample_val)
		
	var stream = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = mix_rate
	stream.stereo = false
	stream.data = data
	return stream

static func generate_buzzer(duration: float, volume: float = 0.5) -> AudioStreamWAV:
	var mix_rate = 44100
	var num_samples = int(duration * mix_rate)
	var data = PackedByteArray()
	data.resize(num_samples * 2)
	
	for i in range(num_samples):
		var t = float(i) / mix_rate
		# Two discordant low frequencies
		var sample = 0.5 * sin(2.0 * PI * 120.0 * t) + 0.5 * sin(2.0 * PI * 124.0 * t)
		
		# Square-like distortion to make it sound buzzier
		if sample > 0.25:
			sample = 0.25
		elif sample < -0.25:
			sample = -0.25
		sample = sample / 0.25
		
		var envelope = exp(-4.0 * t / duration)
		var s = sample * envelope * volume
		var sample_val = int(clamp(s, -1.0, 1.0) * 32767.0)
		data.encode_s16(i * 2, sample_val)
		
	var stream = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = mix_rate
	stream.stereo = false
	stream.data = data
	return stream
