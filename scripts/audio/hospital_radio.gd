extends RefCounted

const LINES := {
	"slippery": "Регистратура просит не падать в обморок в холле. Уборщик только что намыл плитку.",
	"shoecovers": "Бахилы надеваются на обувь. Надевать их на уши можно только после осмотра терапевта.",
	"xray": "Кто подписал рентгеновский снимок словами «внутри скелет», зайдите в отдел кадров.",
	"soda": "Стучать по автомату с газировкой бесполезно. Он сдачи не боится.",
	"coffee": "В ординаторской свежий кофе «Бодрый дефибриллятор». Пульс гарантирован.",
	"lost": "Пациент, забывший в кабинете терапевта совесть, может забрать её у охраны.",
	"blackout": "Просьба не пугаться темноты. Завхоз уже ищет рубильник и фонарь для поисков рубильника.",
	"ghosts": "Бестелесных бывших пациентов просят соблюдать тишину и не пугать живую очередь.",
	"containment": "Просьба следовать указателям в эпидкрыло. Коридорный марафон отменяется.",
	"litter": "Пол в коридоре не считается большой плоской урной. Завхоз просит передать это всем знакомым.",
	"cold": "Пассажиров, примерзающих к лавочке, просим дождаться отопления и не дёргаться.",
	"heat": "В коридоре тропическая жара. Газировка продаётся без путёвки на курорт.",
	"morale": "Дорогие гости, очередь двигается. Если вам кажется иначе, попробуйте посмотреть с другой стороны.",
}

const GENERAL := ["slippery", "shoecovers", "xray", "soda", "coffee", "lost"]

static func choose(sim) -> String:
	if sim.S.get("power_outage") != null: return "blackout"
	if sim.S.get("epi") != null or Sim.Enteric.state(sim).get("phase") == "active": return "containment"
	if not sim.S.get("ghosts", []).is_empty(): return "ghosts"
	if sim.S.litter.size() >= 5: return "litter"
	var season: Dictionary = Wave3Systems.season_info(sim)
	if season.id == "winter" and not sim.S.items.any(func(item): return item.type == "radiator"): return "cold"
	if season.id == "summer" and not sim.S.items.any(func(item): return item.type == "ac_unit"): return "heat"
	return GENERAL[posmod(int(sim.S.get("radio_serial", 0)), GENERAL.size())]

static func broadcast(sim, clip: String, action := false) -> void:
	var caption := "📻 " + str(LINES[clip])
	if action: caption += " (+12% терпения в очереди, +3 репутации)"
	sim.S.last_radio = caption
	sim.S.radio_until = float(sim.S.t) + 9.0
	sim.events.append(["voice_pa", {"key": "radio:" + clip, "clip": "radio_" + clip, "priority": 40 if action else 14}])
	sim.msg(caption, action)
