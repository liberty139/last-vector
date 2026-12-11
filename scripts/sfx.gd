extends Node
## All sounds are synthesised in code at start-up: no third-party audio files, no licensing issues.

const RATE := 22050

var players: Dictionary = {}
var ambient: AudioStreamPlayer


func _ready() -> void:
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
	if players.has(sound):
		var p: AudioStreamPlayer = players[sound]
		p.play()


func start_ambient() -> void:
	if not ambient.playing:
		ambient.play()


func _add(sound: String, stream: AudioStreamWAV, db: float) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	players[sound] = p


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
