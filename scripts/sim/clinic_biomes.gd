class_name ClinicBiomes
extends RefCounted

# Unique exterior atmosphere, 3D terrain biome, weather particles & regional emergencies
# for all 12 campaign levels + sandbox mode (Priority 4.2).

const BIOMES := {
	"meadow": {
		"id": "meadow", "badge": "🌳 Парковый пригород", "ground": "#427435",
		"weather": "none", "temp_c": 0.0, "res_mul": 1.0, "em_bonus": 0,
		"em_cases": [], "em_prefix": "",
	},
	"autumn_hills": {
		"id": "autumn_hills", "badge": "🍂 Осенние холмы", "ground": "#686636",
		"weather": "leaves", "temp_c": -1.2, "autumn_trees": true, "res_mul": 1.0, "em_bonus": 0,
		"em_cases": [], "em_prefix": "",
	},
	"coastal": {
		"id": "coastal", "badge": "🌊 Морская набережная", "ground": "#3f7344",
		"weather": "none", "temp_c": -0.8, "waterfront": true, "res_mul": 1.0, "em_bonus": 0,
		"em_cases": ["soapsneeze", "fizzyblood"], "em_prefix": "🌊 Вызов с набережной",
	},
	"downtown": {
		"id": "downtown", "badge": "🏙 Деловой квартал", "ground": "#456e3b",
		"weather": "none", "temp_c": 0.5, "res_mul": 1.0, "em_bonus": 0,
		"em_cases": ["selfiesyndrome", "yawn"], "em_prefix": "🏙 Вызов из бизнес-центра",
	},
	"science": {
		"id": "science", "badge": "🔬 Академгородок (+15% к науке)", "ground": "#3d6e42",
		"weather": "none", "temp_c": -0.5, "science_towers": true, "res_mul": 1.15, "em_bonus": 150,
		"em_cases": ["statichair", "glowskin", "pixel"], "em_prefix": "🔬 Вызов из НИИ",
	},
	"industrial": {
		"id": "industrial", "badge": "🏭 Промышленный район (+$250 к ЧП)", "ground": "#525c3c",
		"weather": "steam", "temp_c": 1.8, "industrial": true, "res_mul": 1.0, "em_bonus": 250,
		"em_cases": ["rubberjoint", "deflated", "flathead"], "em_prefix": "🏭 ЧП в промзоне",
	},
	"arctic_snow": {
		"id": "arctic_snow", "badge": "❄ Северный тракт (снегопад)", "ground": "#c5d4e2",
		"weather": "snow", "temp_c": -4.5, "snowbanks": true, "res_mul": 1.0, "em_bonus": 200,
		"em_cases": ["pocketwinter", "sneezykidney"], "em_prefix": "❄ Вызов с северного тракта",
	},
	"star_avenue": {
		"id": "star_avenue", "badge": "⭐ Звёздный бульвар", "ground": "#437339",
		"weather": "none", "temp_c": 0.8, "star_bollards": true, "res_mul": 1.0, "em_bonus": 200,
		"em_cases": ["egoplastics", "selfiesyndrome"], "em_prefix": "⭐ Вызов со съёмочной площадки",
	},
	"volcanic_ridge": {
		"id": "volcanic_ridge", "badge": "🌋 Горный Сейсмоград", "ground": "#524e4a",
		"weather": "steam", "temp_c": -1.5, "rocks": true, "res_mul": 1.0, "em_bonus": 300,
		"em_cases": ["rubberjoint", "jellyspine"], "em_prefix": "🌋 Горноспасательный вызов",
	},
	"metropolis": {
		"id": "metropolis", "badge": "🌆 Центр Мегаполиса", "ground": "#485d41",
		"weather": "none", "temp_c": 1.2, "industrial": true, "res_mul": 1.0, "em_bonus": 300,
		"em_cases": ["lowbattery", "bluescreen", "secondshift"], "em_prefix": "🌆 Срочный вызов из центра",
	},
	"resort_island": {
		"id": "resort_island", "badge": "🏖 Курортная набережная (+газировка)", "ground": "#4a803d",
		"weather": "none", "temp_c": 2.4, "waterfront": true, "resort_umbrellas": true, "res_mul": 1.0, "em_bonus": 200,
		"em_cases": ["glowskin", "fizzyblood", "gourmetstomach"], "em_prefix": "🏖 Вызов с пляжа",
	},
	"capital": {
		"id": "capital", "badge": "🏛 Столица Карачуна (зима)", "ground": "#bfd0df",
		"weather": "snow", "temp_c": -3.2, "snowbanks": true, "res_mul": 1.08, "em_bonus": 350,
		"em_cases": ["kingcomplex", "pocketwinter"], "em_prefix": "🏛 Столичный срочный вызов",
	},
}

const LEVEL_MAP: Array[String] = [
	"meadow",
	"autumn_hills",
	"coastal",
	"downtown",
	"science",
	"industrial",
	"arctic_snow",
	"star_avenue",
	"volcanic_ridge",
	"metropolis",
	"resort_island",
	"capital",
]


static func for_level(lv: int, is_sandbox := false) -> Dictionary:
	if is_sandbox:
		return BIOMES["resort_island"]
	var idx: int = clampi(lv, 0, LEVEL_MAP.size() - 1)
	return BIOMES.get(LEVEL_MAP[idx], BIOMES["meadow"])


static func for_sim(sim) -> Dictionary:
	if sim == null or sim.S.is_empty():
		return BIOMES["meadow"]
	return for_level(int(sim.S.get("lv", 0)), bool(sim.S.get("sandbox", false)))


static func temp_offset(sim) -> float:
	var b: Dictionary = for_sim(sim)
	var sea: Dictionary = Wave3Systems.season_info(sim)
	var bid: String = str(b.get("id", "meadow"))
	# Preserve warm summer corridors on level 1 ("autumn_hills") while keeping autumn/winter chill realistic
	if bid == "autumn_hills" and str(sea.get("id", "")) in ["spring", "summer"]:
		return 0.0
	return float(b.get("temp_c", 0.0))


static func active_weather(sim) -> String:
	var b: Dictionary = for_sim(sim)
	var sea: Dictionary = Wave3Systems.season_info(sim)
	if str(sea.get("id", "")) == "winter":
		return "snow"
	return str(b.get("weather", "none"))


static func ground_color(sim) -> Color:
	var b: Dictionary = for_sim(sim)
	var sea: Dictionary = Wave3Systems.season_info(sim)
	if str(sea.get("id", "")) == "winter" and not bool(b.get("resort_umbrellas", false)):
		return Color("#c2d2e0")
	return Color(str(b.get("ground", "#427435")))


static func research_mul(sim) -> float:
	return float(for_sim(sim).get("res_mul", 1.0))


static func emergency_bonus(sim) -> int:
	return int(for_sim(sim).get("em_bonus", 0))


static func emergency_prefix(sim) -> String:
	return str(for_sim(sim).get("em_prefix", ""))


static func pick_emergency_disease(sim, ok_list: Array) -> String:
	if ok_list.is_empty():
		return ""
	var preferred: Array = for_sim(sim).get("em_cases", [])
	var matched: Array = []
	for d in preferred:
		if ok_list.has(d):
			matched.append(d)
	if not matched.is_empty():
		return str(sim.pick(matched))
	return str(sim.pick(ok_list))
