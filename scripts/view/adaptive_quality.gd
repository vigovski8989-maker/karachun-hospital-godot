extends RefCounted

const WINDOW := 2.5
const PRESETS := ["low", "medium", "high"]

var elapsed := 0.0
var frames := 0
var slow := 0
var fast := 0
var warmup := 2.0

func reset() -> void:
	elapsed = 0.0
	frames = 0
	slow = 0
	fast = 0
	warmup = 2.0

func sample(delta: float, current: String, ceiling: String) -> String:
	if delta <= 0.0: return current
	if delta > .25:
		reset()
		return current
	if warmup > 0.0:
		warmup -= delta
		return current
	elapsed += delta
	frames += 1
	if elapsed < WINDOW: return current
	var fps := float(frames) / elapsed
	elapsed = 0.0
	frames = 0
	slow = slow + 1 if fps < 42.0 else 0
	fast = fast + 1 if fps > 55.0 else 0
	var level := PRESETS.find(current)
	var limit := PRESETS.find(ceiling)
	if slow >= 2 and level > 0:
		reset()
		return PRESETS[level - 1]
	if fast >= 6 and level >= 0 and level < limit:
		reset()
		return PRESETS[level + 1]
	return current
