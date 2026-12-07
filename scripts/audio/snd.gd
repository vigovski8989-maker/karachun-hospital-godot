# Synthesized hospital audio engine: warm harmonic SFX, PA vibraphone chimes,
# and procedural stereo lounge / emergency soundtrack (zero external audio asset bloat).
class_name Snd
extends Node

const RATE := 22050
const Ambience = preload("res://scripts/audio/clinic_ambience.gd")
var clinic_ambience: Node3D
var on := true
var music_on := true
var sfx_vol := 0.85
var music_vol := 0.42
var streams := {}
var players: Array[AudioStreamPlayer] = []
var music_lounge: AudioStreamPlayer
var music_tense: AudioStreamPlayer
var _tense_mix := 0.0
var _active_game := false
var last_play := {}
var _dispatch_voice: AudioStreamPlayer
var _dispatch_gap := 0.0
var _dispatch_priority := 0
var _dispatch_pending: Array[Dictionary] = []

func queue_dispatch(announcement: Dictionary) -> void:
	if not on or sfx_vol < .01 or DisplayServer.get_name() == "headless": return
	if _dispatch_pending.any(func(item): return item.key == announcement.key): return
	var item := announcement.duplicate()
	item.expires = Time.get_ticks_msec() + (12000 if item.priority >= 80 else 8500)
	_dispatch_pending.append(item)
	_dispatch_pending.sort_custom(func(a, b): return a.priority > b.priority)
	if _dispatch_pending.size() > 4: _dispatch_pending.resize(4)

func reset_dispatch() -> void:
	_dispatch_pending.clear()
	_dispatch_priority = 0
	_dispatch_gap = 0.0
	if _dispatch_voice: _dispatch_voice.stop()
	if clinic_ambience: clinic_ambience.reset()

func withdraw_dispatch(key: String) -> void:
	_dispatch_pending = _dispatch_pending.filter(func(item): return item.key != key)

func _process(delta: float) -> void:
	_dispatch_gap = maxf(0.0, _dispatch_gap - delta)
	if _dispatch_pending.is_empty(): return
	var now := Time.get_ticks_msec()
	while not _dispatch_pending.is_empty() and _dispatch_pending[0].expires < now:
		_dispatch_pending.pop_front()
	if _dispatch_pending.is_empty() or _dispatch_gap > 0.0: return
	var next: Dictionary = _dispatch_pending[0]
	if _dispatch_voice.playing:
		if next.priority < 82 or next.priority <= _dispatch_priority + 16: return
		_dispatch_voice.stop()
	_dispatch_pending.pop_front()
	_dispatch_priority = next.priority
	dispatch_speak(next.clip)

func dispatch_speak(clip: String) -> void:
	if not on or sfx_vol < .01 or DisplayServer.get_name() == "headless": return
	var radio := clip.begins_with("radio_")
	var path := "res://assets/audio/%s/%s.wav" % ["radio" if radio else "dispatch", clip]
	if radio and not ResourceLoader.exists(path):
		play("pa_chime")
		return
	if not ResourceLoader.exists(path): path = "res://assets/audio/dispatch/generic.wav"
	if not ResourceLoader.exists(path): return
	_dispatch_gap = 1.4
	play("pa_chime")
	_dispatch_voice.stream = load(path)
	_dispatch_voice.volume_db = linear_to_db(sfx_vol) - 10.0
	_dispatch_voice.play()

# [freq_hz, dur_sec, wave, amp, delay_sec, pitch_slide_ratio]
const DEFS := {
	"click": [[640, .045, "warm", .06, 0, 0], [960, .03, "sine", .03, .01, 0]],
	"build": [[220, .09, "warm", .11, 0, 0], [330, .12, "warm", .11, .07, 0]],
	"cash": [[988, .08, "bell", .11, 0, 0], [1318, .18, "bell", .12, .07, 0]],
	"arrive": [[587, .12, "sine", .08, 0, 0], [784, .16, "sine", .08, .11, 0]],
	"bad": [[294, .22, "warm", .11, 0, .78], [220, .28, "warm", .10, .14, .75]],
	"boom": [[92, .45, "sawtooth", .20, 0, .35], [64, .65, "warm", .18, .04, .42]],
	"win": [[523, .22, "bell", .14, 0, 0], [659, .22, "bell", .14, .13, 0], [784, .22, "bell", .14, .26, 0], [1046, .38, "bell", .16, .39, 0]],
	"pa": [[523, .16, "bell", .10, 0, 0], [659, .16, "bell", .10, .14, 0], [784, .28, "bell", .11, .28, 0]],
	"pa_chime": [[659.25, .24, "bell", .11, 0, 0], [523.25, .24, "bell", .11, .20, 0], [783.99, .38, "bell", .12, .40, 0]],
	"burp": [[95, .28, "sawtooth", .08, 0, .58], [72, .22, "warm", .05, .06, .62]],
	"retch": [[140, .20, "sawtooth", .07, 0, .52], [110, .30, "warm", .08, .22, .48]],
	"pickup": [[440, .07, "bell", .10, 0, 1.35], [660, .09, "sine", .09, .04, 1.2]],
	"drop": [[620, .07, "sine", .10, 0, .72], [392, .11, "warm", .10, .04, .85]],
	"heal": [[587, .12, "bell", .09, 0, 0], [740, .12, "bell", .09, .08, 0], [880, .20, "bell", .10, .16, 0]],
	"ghost": [[520, .26, "sine", .08, 0, 1.25], [640, .32, "sine", .08, .20, .78]],
	"siren": [[660, .22, "warm", .09, 0, 0], [880, .22, "warm", .09, .22, 0], [660, .22, "warm", .08, .44, 0]],
	"power_down": [[420, .55, "warm", .14, 0, .32], [210, .60, "sine", .12, .05, .35]],
	"power_up": [[180, .35, "warm", .11, 0, 2.1], [440, .30, "bell", .11, .26, 1.25]],
	"award": [[523, .18, "bell", .13, 0, 0], [659, .18, "bell", .13, .14, 0], [784, .18, "bell", .13, .28, 0], [1046, .42, "bell", .15, .42, 0], [1318, .48, "bell", .12, .56, 0]],
}

func _ready() -> void:
	_dispatch_voice = AudioStreamPlayer.new()
	add_child(_dispatch_voice)
	for k in DEFS:
		streams[k] = _render(DEFS[k])
	for i in 8:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	music_lounge = AudioStreamPlayer.new()
	music_lounge.stream = _render_lounge_loop(false)
	add_child(music_lounge)
	music_tense = AudioStreamPlayer.new()
	music_tense.stream = _render_lounge_loop(true)
	add_child(music_tense)
	if DisplayServer.get_name() != "headless":
		clinic_ambience = Ambience.new()
		add_child(clinic_ambience)
		clinic_ambience.configure(_render)
	_apply_volumes()

func sync_clinic(sim, camera: Camera3D, focus: Vector3, active: bool, dt: float) -> void:
	if clinic_ambience: clinic_ambience.sync(sim, camera, focus, on and active and sfx_vol > .01, sfx_vol * (.35 if _dispatch_voice.playing else 1.0), dt)

func set_active_state(in_game: bool, tense: bool, dt := 0.05) -> void:
	_active_game = in_game
	var want_play := on and music_on and in_game and DisplayServer.get_name() != "headless"
	if want_play:
		if not music_lounge.playing: music_lounge.play()
		if not music_tense.playing: music_tense.play()
	else:
		if music_lounge.playing: music_lounge.stop()
		if music_tense.playing: music_tense.stop()
		return
	var target := 1.0 if tense else 0.0
	_tense_mix = move_toward(_tense_mix, target, dt * 0.8)
	_apply_volumes()

func _apply_volumes() -> void:
	if _dispatch_voice and (not on or sfx_vol < .01): reset_dispatch()
	if music_lounge == null or music_tense == null: return
	var base := music_vol if (on and music_on) else 0.0
	var l_gain := base * (1.0 - _tense_mix * 0.82)
	var t_gain := base * _tense_mix * 0.92
	music_lounge.volume_db = linear_to_db(maxf(0.0001, l_gain)) if l_gain > 0.002 else -80.0
	music_tense.volume_db = linear_to_db(maxf(0.0001, t_gain)) if t_gain > 0.002 else -80.0

func _render(tones: Array) -> AudioStreamWAV:
	var total := 0.0
	for t in tones: total = maxf(total, float(t[4]) + float(t[1]) + 0.04)
	var n := int(total * RATE)
	var buf := PackedFloat32Array(); buf.resize(n)
	for t in tones:
		var f0 := float(t[0])
		var d := float(t[1])
		var typ := str(t[2])
		var v := float(t[3])
		var dl := float(t[4])
		var slide := float(t[5])
		var i0 := int(dl * RATE)
		var ph := 0.0
		var cnt := int((d + 0.03) * RATE)
		var attack := minf(0.008, d * 0.2)
		for i in cnt:
			var tt := float(i) / RATE
			var f := f0 * pow(slide, minf(tt / d, 1.0)) if slide > 0.0 else f0
			ph += f / RATE
			var x := fmod(ph, 1.0)
			var s := 0.0
			match typ:
				"sine": s = sin(TAU * x)
				"warm": s = sin(TAU * x) * 0.78 + sin(TAU * x * 2.0) * 0.16 + sin(TAU * x * 3.0) * 0.06
				"bell": s = sin(TAU * x) * 0.72 + sin(TAU * x * 2.0) * 0.20 + sin(TAU * x * 4.0) * 0.08 * exp(-tt * 14.0)
				"triangle": s = 4.0 * absf(x - 0.5) - 1.0
				"sawtooth": s = (2.0 * x - 1.0) * 0.55 + sin(TAU * x) * 0.45
				_: s = sin(TAU * x)
			var env_a := clampf(tt / maxf(0.001, attack), 0.0, 1.0)
			var g := env_a * v * pow(0.0012 / maxf(0.002, v), minf(tt / d, 1.0)) if tt <= d else 0.0
			var j := i0 + i
			if j < n: buf[j] += s * g
	var bytes := PackedByteArray(); bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(buf[i] * 1.45, -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w

func _render_lounge_loop(tense: bool) -> AudioStreamWAV:
	# 8-bar seamless bossa/Rhodes hospital lounge loop (or brisk emergency pulse when tense=true)
	var beat_dur := 0.42 if tense else 0.55
	var beats := 16
	var dur := beat_dur * float(beats)
	var n := int(dur * RATE)
	var buf := PackedFloat32Array(); buf.resize(n)
	var chords: Array = [
		[174.61, 220.00, 261.63, 329.63], # Fmaj7
		[164.81, 196.00, 246.94, 293.66], # Em7
		[146.83, 174.61, 220.00, 261.63], # Dm7
		[196.00, 246.94, 293.66, 329.63], # G13
	] if not tense else [
		[146.83, 174.61, 220.00, 277.18], # Dm(maj7)/tense
		[155.56, 196.00, 233.08, 293.66], # Ebmaj7#11
		[146.83, 174.61, 220.00, 261.63], # Dm7
		[164.81, 207.65, 246.94, 293.66], # E7
	]
	# Rhodes electric piano chords + walking/bossa bass + soft melody notes
	for bar in 4:
		var ch: Array = chords[bar]
		var bar_t := float(bar * 4) * beat_dur
		# Chord hits on beat 0 and syncopated beat 2.5
		for hit in [[0.0, 2.3 * beat_dur, 0.055], [2.5 * beat_dur, 1.45 * beat_dur, 0.045]]:
			var t0: float = bar_t + float(hit[0])
			var hd: float = float(hit[1])
			var amp: float = float(hit[2])
			var s0 := int(t0 * RATE)
			var cnt := int(hd * RATE)
			for f in ch:
				var freq := float(f)
				for i in cnt:
					var idx := (s0 + i) % n
					var tt := float(i) / RATE
					var env := clampf(tt / 0.018, 0.0, 1.0) * exp(-tt * (2.6 if tense else 1.85))
					var sample := sin(TAU * freq * tt) * 0.80 + sin(TAU * freq * 2.0 * tt) * 0.20 * exp(-tt * 5.0)
					buf[idx] += sample * amp * env
		# Warm upright bass on beats 0, 1.5, 2, 3.5
		var root_f := float(ch[0]) * 0.5
		var fifth_f := root_f * 1.498
		var bass_pat := [[0.0, root_f], [1.5, fifth_f], [2.0, root_f], [3.5, fifth_f]]
		for bp in bass_pat:
			var bt0 := bar_t + float(bp[0]) * beat_dur
			var bf := float(bp[1])
			var bs0 := int(bt0 * RATE)
			var bcnt := int(beat_dur * 0.9 * RATE)
			for i in bcnt:
				var idx := (bs0 + i) % n
				var tt := float(i) / RATE
				var env := clampf(tt / 0.012, 0.0, 1.0) * exp(-tt * 4.8)
				buf[idx] += (sin(TAU * bf * tt) * 0.85 + sin(TAU * bf * 2.0 * tt) * 0.15) * 0.095 * env
		# Gentle vibraphone motif on top
		var motif_f := float(ch[3]) * (2.0 if (bar % 2 == 1) else 1.5)
		var ms0 := int((bar_t + beat_dur * (1.0 if not tense else 0.5)) * RATE)
		var mcnt := int(beat_dur * 1.4 * RATE)
		for i in mcnt:
			var idx := (ms0 + i) % n
			var tt := float(i) / RATE
			var env := clampf(tt / 0.01, 0.0, 1.0) * exp(-tt * 3.8)
			buf[idx] += sin(TAU * motif_f * tt) * 0.032 * env
	# Subtle brushed shaker pulse
	var rng := RandomNumberGenerator.new(); rng.seed = 901
	var subdiv := 2 if not tense else 4
	for step in beats * subdiv:
		var st0 := int(float(step) * (beat_dur / float(subdiv)) * RATE)
		var scnt := int(0.035 * RATE)
		var accent := 0.016 if (step % subdiv == 0) else 0.009
		for i in scnt:
			var idx := (st0 + i) % n
			var env := exp(-float(i) / (0.010 * RATE))
			buf[idx] += rng.randf_range(-1.0, 1.0) * accent * env

	var bytes := PackedByteArray(); bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(buf[i], -0.95, 0.95) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	w.data = bytes
	return w

func play(k: String) -> void:
	if not on or sfx_vol <= 0.01 or not streams.has(k): return
	var now := Time.get_ticks_msec()
	if now - int(last_play.get(k, -1000)) < 60: return
	last_play[k] = now
	var db := linear_to_db(clampf(sfx_vol, 0.01, 1.0))
	for p in players:
		if not p.playing:
			p.volume_db = db
			p.stream = streams[k]
			p.play()
			return
	players[0].volume_db = db
	players[0].stream = streams[k]
	players[0].play()
