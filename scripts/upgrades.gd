extends RefCounted
## Upgrade catalogue. Levels live in `levels`; stats are always derived from them.

const MAX_LEVEL := 5
const COSTS: Array[int] = [40, 100, 220, 420, 750]
const ORDER: Array[String] = ["engine", "tyres", "nitro", "hop", "air", "ram"]
const INFO := {
	"engine": ["ENGINE", "More pull, higher top speed"],
	"tyres": ["TYRES", "Grip harder through corners"],
	"nitro": ["NITRO", "Stronger boost that lasts longer"],
	"hop": ["HOP JETS", "Press F to jump. Higher every level"],
	"air": ["GYRO", "Flip, spin and roll faster"],
	"ram": ["RAM PLATE", "Bonks score more and launch further"],
}

static func fresh() -> Dictionary:
	var d := {}
	for k in ORDER:
		d[k] = 0
	return d

static func cost(level: int) -> int:
	return COSTS[level] if level < MAX_LEVEL else -1

static func stats(l: Dictionary) -> Dictionary:
	return {
		"accel": 10.0 + l.engine * 1.5,
		"top_speed": 36.0 + l.engine * 3.0,
		"grip": 1.5 + l.tyres * 0.17,
		"boost_accel": 17.0 + l.nitro * 2.0,
		"boost_top": 54.0 + l.nitro * 2.4,
		"boost_drain": 0.28 - l.nitro * 0.032,
		"air_control": 1.0 + l.air * 0.14,
		"hop": 0.0 if l.hop == 0 else 5.5 + l.hop * 1.3,
		"ram": 1.0 + l.ram * 0.3,
	}

static func describe(k: String, l: Dictionary) -> String:
	var s := stats(l)
	match k:
		"engine": return "%d km/h" % int(s.top_speed * 3.6)
		"tyres": return "grip %.2f" % s.grip
		"nitro": return "%.1fs of boost" % (1.0 / s.boost_drain)
		"hop": return "locked" if s.hop == 0.0 else "%.1f m high" % (s.hop * s.hop / 33.0)
		"air": return "+%d%% spin" % int(round((s.air_control - 1.0) * 100.0))
		_: return "bonks x%.1f" % s.ram
