extends Node
## Sounds: recorded effects from Kenney's Sci-Fi Sounds and Interface Sounds (CC0, see assets/sfx
## and CREDITS.md); the rest (alarm, radio, reveal chord, cockpit hum) is synthesised in code.

const RATE := 22050
const SFX_DIR := "res://assets/sfx/"
## sound -> layers played together: [file, volume_db, fade out after this many seconds (0 = play to the end)]
const FILES := {
	"click": [["click_001.ogg", -8.0, 0.0]],
	"tick": [["tick_002.ogg", -6.0, 0.0]],
	"error": [["error_006.ogg", -3.0, 0.0]],
	"success": [["confirmation_002.ogg", -3.0, 0.0]],
	"scan": [["forceField_001.ogg", -7.0, 0.0]],
	"open": [["doorOpen_001.ogg", -4.0, 0.0]],
	"impact": [["explosionCrunch_004.ogg", -1.0, 0.0], ["lowFrequency_explosion_000.ogg", 0.0, 0.0]],
	"thrust": [["thrusterFire_000.ogg", -7.0, 3.2]],
	"whoosh": [["spaceEngineLarge_001.ogg", -7.0, 1.9]],
}

var players: Dictionary = {}   # sound -> Array of [AudioStreamPlayer, volume_db, fade_after_s]
var fades: Dictionary = {}     # AudioStreamPlayer -> Tween
var ambient: AudioStreamPlayer


func _ready() -> void:
	for sound in FILES:
		var layers: Array = []
		for f in FILES[sound]:
			var stream: AudioStream = load(SFX_DIR + f[0]) if ResourceLoader.exists(SFX_DIR + f[0]) else null
			if stream == null:
				layers.clear()
				break
			layers.append([_player(stream, f[1]), f[1], f[2]])
		if not layers.is_empty():
			players[sound] = layers
	# synthesised fallbacks: used only where no recorded file is loaded
	_add("click", _synth([[0.0, 1400.0, 0.05, 0.3, "sine"]], 0.07), -6.0)
	_add("radio", _synth([[0.0, 1800.0, 0.03, 0.18, "square"], [0.05, 1500.0, 0.03, 0.14, "square"], [0.0, 0.0, 0.09, 0.05, "noise"]], 0.1), -8.0)
	_add("error", _synth([[0.0, 140.0, 0.4, 0.45, "square"], [0.0, 147.0, 0.4, 0.35, "square"]], 0.45), -4.0)
	_add("success", _synth([[0.0, 523.25, 0.3, 0.35, "sine"], [0.09, 659.25, 0.3, 0.35, "sine"], [0.18, 783.99, 0.35, 0.35, "sine"], [0.27, 1046.5, 0.6, 0.3, "sine"]], 0.9), -4.0)
	_add("alarm", _synth([[0.0, 880.0, 0.18, 0.22, "square"], [0.2, 660.0, 0.18, 0.22, "square"]], 0.42), -9.0)
	_add("tick", _synth([[0.0, 950.0, 0.03, 0.25, "square"]], 0.04), -10.0)
	_add("open", _synth([[0.0, 0.0, 0.5, 0.35, "noise"], [0.0, 220.0, 0.5, 0.2, "sine"]], 0.55), -6.0)
	_add("reveal", _synth([[0.0, 523.25, 1.3, 0.25, "sine"], [0.0, 659.25, 1.3, 0.22, "sine"], [0.0, 783.99, 1.3, 0.22, "sine"], [0.06, 1567.98, 1.0, 0.12, "sine"], [0.12, 2093.0, 0.9, 0.08, "sine"]], 1.4), -4.0)
	_add("scan", _synth([[0.0, 400.0, 0.9, 0.2, "sine", 1600.0], [0.0, 800.0, 0.9, 0.06, "square", 3200.0]], 0.95), -9.0)
	_add("impact", _synth([[0.0, 0.0, 2.6, 0.9, "rumble"], [0.0, 70.0, 1.3, 0.55, "sine", 32.0], [0.0, 0.0, 0.35, 0.35, "noise"]], 2.7), -1.0)
	_add("thrust", _synth([[0.0, 0.0, 3.2, 0.8, "rumble"], [0.0, 58.0, 3.2, 0.18, "square", 48.0]], 3.2), -5.0)
	_add("whoosh", _synth([[0.0, 0.0, 1.8, 0.7, "rumble"], [0.0, 320.0, 1.8, 0.12, "sine", 70.0]], 1.9), -3.0)
	_add("warn", _synth([[0.0, 520.0, 0.22, 0.24, "square"], [0.28, 520.0, 0.22, 0.24, "square"]], 0.55), -8.0)
	ambient = AudioStreamPlayer.new()
	ambient.stream = _hum()
	ambient.volume_db = -16.0
	add_child(ambient)


func play(sound: String) -> void:
	if not players.has(sound):
		return
	for layer in players[sound]:
		var p: AudioStreamPlayer = layer[0]
		if fades.has(p):
			var old: Tween = fades[p]
			old.kill()
			fades.erase(p)
		p.volume_db = layer[1]
		p.play()
		var cut: float = layer[2]
		if cut > 0.0:
			var tw := create_tween()
			tw.tween_interval(maxf(cut - 0.6, 0.0))
			tw.tween_property(p, "volume_db", -40.0, 0.6)
			tw.tween_callback(p.stop)
			fades[p] = tw


func start_ambient() -> void:
	if not ambient.playing:
		ambient.play()


func _player(stream: AudioStream, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	return p


func _add(sound: String, stream: AudioStreamWAV, db: float) -> void:
	if not players.has(sound):
		players[sound] = [[_player(stream, db), db, 0.0]]


## notes: [start_s, freq_hz, length_s, volume, "sine"|"square"|"noise"|"rumble", optional end_freq_hz for a sweep]
func _synth(notes: Array, total: float) -> AudioStreamWAV:
	var n := int(total * RATE)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for note in notes:
		var start := int(float(note[0]) * RATE)
		var f: float = note[1]
		var length_s: float = note[2]
		var vol: float = note[3]
		var wave: String = note[4]
		var f2: float = float(note[5]) if note.size() > 5 else f
		var length := int(length_s * RATE)
		var lp := 0.0
		for k in length:
			var idx := start + k
			if idx >= n:
				break
			var t := float(k) / RATE
			var env := minf(1.0, t * 300.0) * exp(-3.0 * t / length_s)
			var phase := f * t + (f2 - f) * t * t / (2.0 * length_s)  # linear frequency sweep
			var s := 0.0
			match wave:
				"sine":
					s = sin(TAU * phase)
				"square":
					s = 0.5 if fmod(phase, 1.0) < 0.5 else -0.5
				"noise":
					s = randf() * 2.0 - 1.0
				"rumble":  # low-passed noise: engines, impacts
					lp = lp * 0.965 + (randf() * 2.0 - 1.0) * 0.035
					s = clampf(lp * 5.0, -1.0, 1.0)
			buf[idx] += s * vol * env
	return _to_wav(buf, false)


## Low station hum: 55 Hz + 110 Hz (whole number of cycles in 4 s, so the loop is seamless) + soft air noise.
func _hum() -> AudioStreamWAV:
	var n := 4 * RATE
	var buf := PackedFloat32Array()
	buf.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		lp = lp * 0.97 + (randf() * 2.0 - 1.0) * 0.03
		buf[i] = sin(TAU * 55.0 * t) * 0.35 + sin(TAU * 110.0 * t) * 0.15 + lp * 0.6
	return _to_wav(buf, true)


func _to_wav(buf: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = buf.size()
	return w
