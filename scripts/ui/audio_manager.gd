class_name AudioManager
extends Node
## Original procedural audio for Cable Chaos. Every sound, the hall ambience
## and the cozy ambient music loop are synthesized at runtime as 16-bit WAV
## streams. No external audio assets are required.

const SAMPLE_RATE := 22050
const SFX_POOL_SIZE := 10

const SFX_MIN_INTERVAL_MS: Dictionary = {
	"clean": 220,
	"vent": 260,
	"loosen": 200,
	"plug": 55,
	"press": 70,
	"grab": 50,
	"drop": 60,
	"reject": 140,
	"complete": 120,
	"row_complete": 400,
	"hall_online": 800,
	"upgrade": 120,
	"click": 35,
	"error": 120,
	"emote": 150,
	"chat": 100,
}

var _streams: Dictionary = {}
var _sfx_players: Array[AudioStreamPlayer] = []
var _music_player: AudioStreamPlayer
var _ambience_player: AudioStreamPlayer
var _last_played_ms: Dictionary = {}
var _next_player: int = 0
var _music_bus: int = -1
var _sfx_bus: int = -1
var _rng_seed: float = 17.31
var _headless: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_headless = DisplayServer.get_name() == "headless"
	_setup_buses()
	_build_streams()
	_setup_players()
	Events.sfx_requested.connect(_on_sfx_requested)
	Events.settings_changed.connect(_on_settings_changed)
	Events.game_started.connect(_on_game_started)
	Events.game_loaded.connect(_on_music_related_event)
	Events.net_state_applied.connect(_on_music_related_event)
	Events.upgrade_purchased.connect(_on_upgrade_purchased)
	Events.game_reset.connect(_on_game_reset)
	_apply_volumes()
	_update_music_state()
	if not _headless and _ambience_player != null and _streams.has("ambience"):
		_ambience_player.stream = _streams["ambience"]
		_ambience_player.play()


# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func _exit_tree() -> void:
	# Release streams and stop playbacks so the audio server does not keep
	# references alive at shutdown (prevents ObjectDB leak warnings).
	for p in _sfx_players:
		if is_instance_valid(p):
			p.stop()
			p.stream = null
	if _music_player != null and is_instance_valid(_music_player):
		_music_player.stop()
		_music_player.stream = null
	if _ambience_player != null and is_instance_valid(_ambience_player):
		_ambience_player.stop()
		_ambience_player.stream = null
	_streams.clear()


func _setup_buses() -> void:
	_music_bus = _ensure_bus("Music")
	_sfx_bus = _ensure_bus("SFX")


func _ensure_bus(bus_name: String) -> int:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx != -1:
		return idx
	AudioServer.add_bus()
	idx = AudioServer.bus_count - 1
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")
	return idx


func _setup_players() -> void:
	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_sfx_players.append(p)
	_music_player = AudioStreamPlayer.new()
	_music_player.bus = "Music"
	_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_music_player)
	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.bus = "SFX"
	_ambience_player.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ambience_player)


func _build_streams() -> void:
	_streams.clear()
	_streams["grab"] = _sfx_grab()
	_streams["drop"] = _sfx_drop()
	_streams["plug"] = _sfx_plug()
	_streams["reject"] = _sfx_reject()
	_streams["loosen"] = _sfx_loosen()
	_streams["press"] = _sfx_press()
	_streams["clean"] = _sfx_clean()
	_streams["vent"] = _sfx_vent()
	_streams["upgrade"] = _sfx_arpeggio([523.25, 659.25, 783.99, 1046.5], 0.075, 0.55, 0.66)
	_streams["complete"] = _sfx_two_note(659.25, 880.0, 0.30, 0.12)
	_streams["row_complete"] = _sfx_arpeggio([523.25, 659.25, 783.99, 1046.5, 1318.5], 0.085, 0.85, 0.72)
	_streams["hall_online"] = _sfx_hall_online()
	_streams["click"] = _sfx_click()
	_streams["error"] = _sfx_error()
	_streams["emote"] = _sfx_emote()
	_streams["chat"] = _sfx_chat()
	_streams["ambience"] = _make_ambience()
	_streams["music"] = _make_music()


# ---------------------------------------------------------------------------
# Low-level PCM helpers
# ---------------------------------------------------------------------------

func _float_to_wav(samples: PackedFloat32Array, rate: int = SAMPLE_RATE, loop: bool = false) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	var count := samples.size()
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in range(count):
		var v := int(round(clampf(samples[i], -1.0, 1.0) * 32767.0))
		bytes.encode_s16(i * 2, v)
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = count
	else:
		wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return wav


func _render_func(duration: float, fn: Callable, rate: int = SAMPLE_RATE, loop: bool = false) -> AudioStreamWAV:
	var count := maxi(1, int(round(duration * float(rate))))
	var samples := PackedFloat32Array()
	samples.resize(count)
	for i in range(count):
		var t := float(i) / float(rate)
		var u := float(i) / float(maxi(1, count - 1))
		samples[i] = clampf(float(fn.call(t, u)), -1.0, 1.0)
	return _float_to_wav(samples, rate, loop)


func _noise(i: int, seed_val: float = 0.0) -> float:
	var x := sin(float(i) * 12.9898 + seed_val * 78.233 + _rng_seed) * 43758.5453
	return (x - floor(x)) * 2.0 - 1.0


func _smooth_attack(t: float, attack: float) -> float:
	if attack <= 0.0001:
		return 1.0
	return clampf(t / attack, 0.0, 1.0)


# ---------------------------------------------------------------------------
# SFX generators
# ---------------------------------------------------------------------------

func _sfx_grab() -> AudioStreamWAV:
	return _render_func(0.12, func(t: float, _u: float) -> float:
		var dur := 0.12
		var ph := TAU * (240.0 * t + 0.5 * (420.0 - 240.0) * t * t / dur)
		var env := exp(-t * 21.0) * _smooth_attack(t, 0.006)
		return (sin(ph) * 0.52 + sin(ph * 2.0) * 0.12) * env
	)


func _sfx_drop() -> AudioStreamWAV:
	return _render_func(0.16, func(t: float, _u: float) -> float:
		var env := exp(-t * 20.0) * _smooth_attack(t, 0.004)
		var body := sin(TAU * (150.0 * t - 220.0 * t * t)) * 0.6
		var click := _noise(int(t * SAMPLE_RATE), 2.0) * exp(-t * 120.0) * 0.25
		return (body + click) * env
	)


func _sfx_plug() -> AudioStreamWAV:
	return _render_func(0.24, func(t: float, _u: float) -> float:
		var click := _noise(int(t * SAMPLE_RATE), 3.0) * exp(-t * 150.0) * 0.35
		var chime_env := exp(-t * 13.0) * _smooth_attack(t, 0.006)
		var chime := (sin(TAU * 659.25 * t) * 0.34 + sin(TAU * 987.77 * t) * 0.20 + sin(TAU * 1318.5 * t) * 0.09) * chime_env
		return click + chime
	)


func _sfx_reject() -> AudioStreamWAV:
	return _render_func(0.30, func(t: float, _u: float) -> float:
		var dur := 0.30
		var ph := TAU * (150.0 * t - 0.5 * (150.0 - 92.0) * t * t / dur)
		var trem := 0.72 + 0.28 * sin(TAU * 34.0 * t)
		var buzz := (sin(ph) * 0.44 + signf(sin(ph)) * 0.10 + sin(ph * 2.0) * 0.08) * trem
		var env := exp(-t * 7.5) * _smooth_attack(t, 0.006)
		var thump := sin(TAU * 70.0 * t) * exp(-t * 28.0) * 0.3
		return buzz * env + thump
	)


func _sfx_loosen() -> AudioStreamWAV:
	return _render_func(0.22, func(t: float, _u: float) -> float:
		var dur := 0.22
		var wob := 0.5 + 0.5 * sin(TAU * 17.0 * t)
		var ph := TAU * (430.0 * t - 0.5 * (430.0 - 215.0) * t * t / dur)
		var env := exp(-t * 9.0) * _smooth_attack(t, 0.008)
		return (sin(ph) * 0.36 + sin(ph * 1.5) * 0.09) * env * (0.55 + 0.45 * wob)
	)


func _sfx_press() -> AudioStreamWAV:
	return _render_func(0.12, func(t: float, _u: float) -> float:
		var click := _noise(int(t * SAMPLE_RATE), 5.0) * exp(-t * 170.0) * 0.32
		var dur := 0.12
		var ph := TAU * (480.0 * t + 0.5 * (760.0 - 480.0) * t * t / dur)
		var env := exp(-t * 26.0) * _smooth_attack(t, 0.004)
		return click + sin(ph) * 0.42 * env
	)


func _sfx_clean() -> AudioStreamWAV:
	return _render_func(0.22, func(t: float, _u: float) -> float:
		var i := int(t * SAMPLE_RATE)
		var n := _noise(i, 7.0) * 0.55 + _noise(i * 2 + 3, 8.0) * 0.25
		var env := sin(clampf(t / 0.22, 0.0, 1.0) * PI)
		var puff := 0.6 + 0.4 * sin(TAU * 11.0 * t)
		return n * env * puff * 0.34
	)


func _sfx_vent() -> AudioStreamWAV:
	var smooth_state := [0.0]
	return _render_func(0.34, func(t: float, _u: float) -> float:
		var i := int(t * SAMPLE_RATE)
		var raw := _noise(i, 11.0) * 0.5 + _noise(i * 3 + 5, 12.0) * 0.15
		smooth_state[0] = lerpf(float(smooth_state[0]), raw, 0.16)
		var u := clampf(t / 0.34, 0.0, 1.0)
		var env := sin(u * PI) * (0.75 + 0.25 * sin(TAU * 6.0 * t))
		var sweep := sin(TAU * (120.0 * t + 40.0 * t * t)) * 0.10
		return (float(smooth_state[0]) * 0.85 + sweep) * env
	)


func _sfx_click() -> AudioStreamWAV:
	return _render_func(0.055, func(t: float, _u: float) -> float:
		var env := exp(-t * 75.0)
		return (sin(TAU * 820.0 * t) * 0.32 + _noise(int(t * SAMPLE_RATE), 4.0) * 0.12) * env
	)


func _sfx_error() -> AudioStreamWAV:
	return _render_func(0.22, func(t: float, _u: float) -> float:
		var gate := 0.0
		if t < 0.085:
			gate = exp(-t * 22.0) * _smooth_attack(t, 0.004)
		elif t > 0.115:
			var t2 := t - 0.115
			gate = exp(-t2 * 20.0) * _smooth_attack(t2, 0.004)
		return sin(TAU * 196.0 * t) * gate * 0.42
	)


func _sfx_emote() -> AudioStreamWAV:
	return _render_func(0.14, func(t: float, _u: float) -> float:
		var dur := 0.14
		var ph := TAU * (420.0 * t + 0.5 * (880.0 - 420.0) * t * t / dur)
		var env := exp(-t * 22.0) * _smooth_attack(t, 0.004)
		return (sin(ph) * 0.38 + sin(ph * 2.0) * 0.08) * env
	)


func _sfx_chat() -> AudioStreamWAV:
	return _render_func(0.16, func(t: float, _u: float) -> float:
		var env := exp(-t * 20.0) * _smooth_attack(t, 0.005)
		return (sin(TAU * 987.8 * t) * 0.26 + sin(TAU * 1318.5 * t) * 0.18) * env
	)


func _sfx_two_note(f1: float, f2: float, dur: float, gap: float) -> AudioStreamWAV:
	return _render_func(dur, func(t: float, _u: float) -> float:
		var v := 0.0
		if t < gap + 0.25:
			var e1 := exp(-t * 11.0) * _smooth_attack(t, 0.005)
			v += (sin(TAU * f1 * t) * 0.36 + sin(TAU * f1 * 2.0 * t) * 0.08) * e1
		if t >= gap:
			var t2 := t - gap
			var e2 := exp(-t2 * 10.0) * _smooth_attack(t2, 0.005)
			v += (sin(TAU * f2 * t2) * 0.38 + sin(TAU * f2 * 2.0 * t2) * 0.09) * e2
		return v
	)


func _sfx_arpeggio(notes: Array, spacing: float, dur: float, gain: float) -> AudioStreamWAV:
	return _render_func(dur, func(t: float, _u: float) -> float:
		var v := 0.0
		for k in range(notes.size()):
			var start := float(k) * spacing
			if t >= start:
				var dt := t - start
				if dt < 0.75:
					var f := float(notes[k])
					var e := exp(-dt * 7.5) * _smooth_attack(dt, 0.008)
					v += (sin(TAU * f * dt) * 0.32 + sin(TAU * f * 2.0 * dt) * 0.07 + sin(TAU * f * 3.0 * dt) * 0.025) * e
		return v * gain
	)


func _sfx_hall_online() -> AudioStreamWAV:
	var notes := [392.0, 523.25, 659.25, 783.99, 1046.5, 1318.5, 1568.0]
	return _render_func(2.2, func(t: float, _u: float) -> float:
		var v := 0.0
		for k in range(notes.size()):
			var start := float(k) * 0.105
			if t >= start:
				var dt := t - start
				var f := float(notes[k])
				var e := exp(-dt * 3.8) * _smooth_attack(dt, 0.01)
				v += (sin(TAU * f * dt) * 0.24 + sin(TAU * f * 2.0 * dt) * 0.055) * e
		# Warm closing chord.
		var chord_env := _smooth_attack(t, 0.25) * exp(-maxf(0.0, t - 0.55) * 2.2)
		v += (sin(TAU * 261.63 * t) * 0.10 + sin(TAU * 329.63 * t) * 0.08 + sin(TAU * 392.0 * t) * 0.08 + sin(TAU * 523.25 * t) * 0.06) * chord_env
		return v * 0.82
	)


func _make_ambience() -> AudioStreamWAV:
	# Soft hall fan + low room hum, 4 s seamless loop.
	var dur := 4.0
	var count := int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	var smooth := 0.0
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var raw := _noise(i, 21.0) * 0.5 + _noise(i * 2 + 9, 22.0) * 0.2
		smooth = lerpf(smooth, raw, 0.045)
		var u := float(i) / float(count)
		var fade := minf(1.0, minf(u / 0.04, (1.0 - u) / 0.04))
		var hum := sin(TAU * 50.0 * t) * 0.07 + sin(TAU * 100.0 * t) * 0.035 + sin(TAU * 150.0 * t) * 0.015
		buf[i] = smooth * 0.36 * (0.85 + 0.15 * sin(TAU * 0.5 * t)) * fade + hum * 0.35
	return _float_to_wav(buf, SAMPLE_RATE, true)


func _make_music() -> AudioStreamWAV:
	# "Night Shift Glow": 4 bars of a cozy, slow D-major ambient progression.
	# 4 bars * 2.2 s = 8.8 s seamless loop. Original composition.
	var bar_len := 2.2
	var bars := 4
	var dur := bar_len * float(bars)
	var count := int(round(dur * float(SAMPLE_RATE)))
	var buf := PackedFloat32Array()
	buf.resize(count)
	var chords: Array = [
		[146.83, 185.0, 220.0, 277.18, 329.63],   # Dmaj9
		[123.47, 146.83, 185.0, 220.0, 329.63],   # Bm11
		[98.0, 123.47, 146.83, 185.0, 220.0],     # Gmaj9
		[110.0, 138.59, 164.81, 185.0, 246.94],   # A6/9
	]
	var roots := [73.42, 61.74, 49.0, 55.0]
	# Pad layer.
	for i in range(count):
		var t := float(i) / float(SAMPLE_RATE)
		var bar := int(t / bar_len) % bars
		var lt := fmod(t, bar_len)
		var env := minf(1.0, lt / 0.5) * minf(1.0, (bar_len - lt) / 0.6)
		env = env * env * (3.0 - 2.0 * env)
		var chord: Array = chords[bar]
		var v := 0.0
		for k in range(chord.size()):
			var f := float(chord[k])
			v += sin(TAU * f * t + float(k) * 0.4) * 0.050
			v += sin(TAU * f * 1.004 * t + 0.9 + float(k) * 0.3) * 0.026
		# Gentle slow tremolo.
		v *= env * (0.86 + 0.14 * sin(TAU * 0.227 * t))
		buf[i] += v
	# Soft bass notes per bar.
	for b in range(bars):
		var start_i := int(float(b) * bar_len * float(SAMPLE_RATE))
		var note_len := int(1.15 * float(SAMPLE_RATE))
		var f_root := float(roots[b])
		for j in range(note_len):
			var idx := (start_i + j) % count
			var dt := float(j) / float(SAMPLE_RATE)
			var e := _smooth_attack(dt, 0.03) * exp(-dt * 2.6)
			buf[idx] += (sin(TAU * f_root * dt) * 0.085 + sin(TAU * f_root * 2.0 * dt) * 0.035) * e
	# Bell arpeggio (original motif: root, 5th, 9th, 3rd over each bar).
	var arp_patterns: Array = [
		[0, 2, 4, 3],
		[1, 3, 4, 2],
		[0, 2, 3, 4],
		[1, 2, 4, 3],
	]
	var arp_times: Array = [0.28, 0.78, 1.28, 1.78]
	for b in range(bars):
		var chord: Array = chords[b]
		var pat: Array = arp_patterns[b]
		for n in range(4):
			var start := float(b) * bar_len + float(arp_times[n])
			var f_note := float(chord[int(pat[n])]) * 2.0
			if n == 3:
				f_note *= 1.5
			var start_i2 := int(round(start * float(SAMPLE_RATE)))
			var note_dur := 0.95
			var n_count := int(note_dur * float(SAMPLE_RATE))
			for j in range(n_count):
				var idx2 := (start_i2 + j) % count
				var dt2 := float(j) / float(SAMPLE_RATE)
				var e2 := _smooth_attack(dt2, 0.006) * exp(-dt2 * 5.6)
				var bell := sin(TAU * f_note * dt2) * 0.28 + sin(TAU * f_note * 2.0 * dt2) * 0.055 + sin(TAU * f_note * 3.01 * dt2) * 0.02
				buf[idx2] += bell * e2 * 0.21
	# Normalize softly and apply loop-safe global envelope at the very edges.
	var peak := 0.0001
	for i in range(count):
		peak = maxf(peak, absf(buf[i]))
	var gain := 0.80 / peak
	for i in range(count):
		var u := float(i) / float(count)
		var edge := minf(1.0, minf(u / 0.015, (1.0 - u) / 0.015))
		buf[i] = clampf(buf[i] * gain * edge, -0.95, 0.95)
	return _float_to_wav(buf, SAMPLE_RATE, true)


# ---------------------------------------------------------------------------
# Playback / mixing
# ---------------------------------------------------------------------------

func _on_sfx_requested(sfx_name: String, _position: Vector3) -> void:
	play_sfx(sfx_name)


func play_sfx(sfx_name: String) -> void:
	if _headless or not _streams.has(sfx_name):
		return
	if float(GameState.get_setting("volume_sfx", 0.85)) <= 0.001:
		return
	var now := Time.get_ticks_msec()
	var min_interval := int(SFX_MIN_INTERVAL_MS.get(sfx_name, 30))
	if _last_played_ms.has(sfx_name) and now - int(_last_played_ms[sfx_name]) < min_interval:
		return
	_last_played_ms[sfx_name] = now
	if _sfx_players.is_empty():
		return
	var chosen: AudioStreamPlayer = null
	for i in range(_sfx_players.size()):
		var idx := (_next_player + i) % _sfx_players.size()
		if not _sfx_players[idx].playing:
			chosen = _sfx_players[idx]
			_next_player = (idx + 1) % _sfx_players.size()
			break
	if chosen == null:
		chosen = _sfx_players[_next_player % _sfx_players.size()]
		_next_player = (_next_player + 1) % _sfx_players.size()
	chosen.stream = _streams[sfx_name]
	chosen.pitch_scale = 1.0
	chosen.play()


func _apply_volumes() -> void:
	if _music_bus < 0 or _sfx_bus < 0:
		return
	var master := clampf(float(GameState.get_setting("volume_master", 0.85)), 0.0, 1.0)
	var music := clampf(float(GameState.get_setting("volume_music", 0.55)), 0.0, 1.0)
	var sfx := clampf(float(GameState.get_setting("volume_sfx", 0.85)), 0.0, 1.0)
	AudioServer.set_bus_volume_db(0, _lin_to_db(master))
	AudioServer.set_bus_volume_db(_music_bus, _lin_to_db(music * 0.75))
	AudioServer.set_bus_volume_db(_sfx_bus, _lin_to_db(sfx * 0.95))
	AudioServer.set_bus_mute(0, master <= 0.001)
	AudioServer.set_bus_mute(_music_bus, music <= 0.001)
	AudioServer.set_bus_mute(_sfx_bus, sfx <= 0.001)


func _lin_to_db(v: float) -> float:
	if v <= 0.001:
		return -80.0
	return linear_to_db(v)


func _on_settings_changed() -> void:
	_apply_volumes()
	_update_music_state()


func _on_game_started(_is_multiplayer: bool) -> void:
	_update_music_state()


func _on_game_reset() -> void:
	# Reset is emitted before game_active toggles; defer the music refresh.
	call_deferred("_update_music_state")


func _on_music_related_event() -> void:
	_update_music_state()


func _on_upgrade_purchased(upgrade_id: String, _level: int) -> void:
	if upgrade_id == "music_system":
		_update_music_state()


func _update_music_state() -> void:
	if _headless or _music_player == null or not _streams.has("music"):
		return
	var music_allowed := bool(GameState.get_setting("music_enabled", true))
	var unlocked := true
	if GameState.game_active:
		unlocked = GameState.get_stat("music_system") >= 1.0
	var should_play := music_allowed and unlocked
	if should_play:
		if not _music_player.playing:
			_music_player.stream = _streams["music"]
			_music_player.play()
	elif _music_player.playing:
		_music_player.stop()


func stop_all_sfx() -> void:
	for p in _sfx_players:
		p.stop()
	if _music_player != null:
		_music_player.stop()
	if _ambience_player != null:
		_ambience_player.stop()
