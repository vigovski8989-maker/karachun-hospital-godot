extends RefCounted

const WINDOW := 2.5
const PRESETS := ["low", "medium", "high"]

var elapsed := 0.0
var frames := 0
var slow := 0
var fast := 0
var warmup := 2.0
var cpu_sum := 0.0
var gpu_sum := 0.0
# Set when the last slow interval was CPU-bound: a lighter graphics preset would not help there, so the
# caller eases CPU work instead (distant animation step). Cleared by a fast interval or a GPU-bound one.
var cpu_bound := false

func reset() -> void:
	elapsed = 0.0
	frames = 0
	slow = 0
	fast = 0
	warmup = 2.0
	cpu_sum = 0.0
	gpu_sum = 0.0

# cpu_ms / gpu_ms: measured CPU (game logic of the last frame + render submission) and GPU time. Zero when unknown
# (headless, or no measurement yet): then every slow interval counts as GPU-bound, as before.
func sample(delta: float, current: String, ceiling: String, cpu_ms := 0.0, gpu_ms := 0.0) -> String:
	if delta <= 0.0: return current
	if delta > .25:
		reset()
		return current
	if warmup > 0.0:
		warmup -= delta
		return current
	elapsed += delta
	frames += 1
	cpu_sum += cpu_ms
	gpu_sum += gpu_ms
	if elapsed < WINDOW: return current
	var fps := float(frames) / elapsed
	var cpu_avg := cpu_sum / float(frames)
	var gpu_avg := gpu_sum / float(frames)
	elapsed = 0.0
	frames = 0
	cpu_sum = 0.0
	gpu_sum = 0.0
	slow = slow + 1 if fps < 42.0 else 0
	fast = fast + 1 if fps > 55.0 else 0
	if fast > 0: cpu_bound = false
	var level := PRESETS.find(current)
	var limit := PRESETS.find(ceiling)
	if slow >= 2 and cpu_avg > 0.0 and gpu_avg > 0.0:
		cpu_bound = cpu_avg > gpu_avg * 1.15
		if cpu_bound:
			slow = 0
			return current
	if slow >= 2 and level > 0:
		reset()
		return PRESETS[level - 1]
	if fast >= 6 and level >= 0 and level < limit:
		reset()
		return PRESETS[level + 1]
	return current
