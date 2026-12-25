class_name InboxModal
extends RefCounted
const POACH_ID := -2

# Full-screen & windowed «Входящие ✉ / Все этапы / Архив» missions viewer with
# large readable typography, tilted Polaroid staff portrait, witty quotes, and Принять / Отказать actions.

class PolaroidPortrait extends Control:
	var role: String = "doctor"
	var seed_key: String = ""
	var scale_factor: float = 1.0
	var portrait_tex: Texture2D = null

	func _init(p_role := "doctor", p_seed := "", p_scale := 1.0, p_variant := -1) -> void:
		role = p_role
		seed_key = p_seed
		scale_factor = p_scale
		custom_minimum_size = Vector2(124.0, 138.0) * p_scale
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var portrait_role: String = role if role.trim_prefix("guest_") in ["doctor", "nurse", "receptionist", "dispatcher", "handyman", "orderly"] else "doctor"
		var hsh: int = absi(hash(seed_key + ":" + role))
		var variant: int = posmod(p_variant if p_variant >= 0 else hsh, StaffProfiles.PORTRAIT_VARIANTS)
		portrait_tex = WorldView.StaffFaces.portrait({"portrait": variant}, portrait_role)

	func _draw() -> void:
		var center := size * 0.5
		var tilt: float = deg_to_rad(-4.5)
		draw_set_transform(center, tilt, Vector2.ONE * scale_factor)

		var fw := 106.0
		var fh := 122.0
		var frame_rect := Rect2(-fw * 0.5, -fh * 0.5, fw, fh)
		draw_rect(Rect2(frame_rect.position + Vector2(3.5, 5.5), frame_rect.size), Color(0.05, 0.12, 0.11, 0.28), true)
		draw_rect(frame_rect, Color("#fbf9f2"), true)
		draw_rect(frame_rect, Color("#d4d8ce"), false, 1.5, true)

		var photo_rect := Rect2(-fw * 0.5 + 7.0, -fh * 0.5 + 7.0, fw - 14.0, fh - 26.0)
		if portrait_tex != null:
			draw_texture_rect(portrait_tex, photo_rect, false)
		else:
			draw_rect(photo_rect, Color("#cde0e4"), true)

		draw_rect(photo_rect, Color(0.10, 0.16, 0.15, 0.22), false, 1.2, true)
		draw_rect(Rect2(-14.0, -fh * 0.5 - 4.0, 28.0, 9.0), Color(0.96, 0.91, 0.72, 0.78), true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func render(hud, sim, selected_id := -1, tab_mode := "inbox") -> void:
	if not LevelMissions.is_enabled(sim):
		LevelMissions.enable(sim)
	LevelMissions.tick(sim)
	LevelMissions.mark_all_seen(sim)

	var wide: bool = hud.size.x >= 820.0
	var full: bool = bool(hud._inbox_fullscreen) and wide
	var st: Dictionary = LevelMissions.state(sim)
	var inbox_list: Array = st.get("inbox", []).duplicate()
	var offer = sim.S.get("poach_offer")
	if offer:
		inbox_list.push_front({"id": POACH_ID, "kind": "poach", "title": "Предложение сотруднику", "header": "Переход в другую больницу"})
	var arch_list: Array = st.get("archive", [])
	var active_tab: String = tab_mode
	if active_tab == "inbox" and inbox_list.is_empty() and not arch_list.is_empty():
		active_tab = "stages"

	hud.open_modal()
	hud._inbox_modal_open = true

	var top_bar := VBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 8)
	hud.modal_vb.add_child(top_bar)
	var heading := HBoxContainer.new()
	top_bar.add_child(heading)
	var tabs := HFlowContainer.new()
	tabs.add_theme_constant_override("h_separation", 8)
	tabs.add_theme_constant_override("v_separation", 6)
	top_bar.add_child(tabs)

	var fs_tab: int = 20 if full else 17
	var b_in: Button = hud.btn("Входящие %d" % inbox_list.size(), func():
		render(hud, sim, -1, "inbox"), "on" if active_tab == "inbox" else "")
	b_in.add_theme_font_size_override("font_size", fs_tab)
	var b_st: Button = hud.btn("Все этапы", func():
		render(hud, sim, -1, "stages"), "on" if active_tab == "stages" else "")
	b_st.add_theme_font_size_override("font_size", fs_tab)
	var b_ar: Button = hud.btn("Архив %d" % arch_list.size(), func():
		render(hud, sim, -1, "archive"), "on" if active_tab == "archive" else "")
	b_ar.add_theme_font_size_override("font_size", fs_tab)
	tabs.add_child(b_in)
	tabs.add_child(b_st)
	tabs.add_child(b_ar)

	var stage_now: int = mini(3, int(st.get("stage", 0)) + 1)
	var stage_done: bool = int(st.get("stage", 0)) >= 3
	var stage_lbl := UIKit.label(
		"✅ Все отделения открыты" if stage_done else ("🏥 %s  ·  Этап %d / 3" % [str(sim.L().name), stage_now]),
		20 if full else 16, UIKit.ACCENT if stage_done else UIKit.TEXT, true
	)
	stage_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stage_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_child(stage_lbl)

	if wide:
		var toggle_b: Button = hud.btn("Компактно" if full else "Во весь экран", func():
			hud._inbox_fullscreen = not hud._inbox_fullscreen
			render(hud, sim, selected_id, active_tab), "teal")
		toggle_b.add_theme_font_size_override("font_size", 17)
		heading.add_child(toggle_b)

	heading.add_child(hud._tool("Закрыть задания", "close", hud.close_modal))

	if active_tab == "stages":
		_render_stages_roadmap(hud, sim, st, full)
		hud.modal_done()
		return

	var list: Array = inbox_list if active_tab == "inbox" else arch_list
	var sel_item: Dictionary = {}
	for it in list:
		if int(it.get("id", -1)) == selected_id:
			sel_item = it
			break
	if sel_item.is_empty() and not list.is_empty():
		sel_item = list[0]
		selected_id = int(sel_item.get("id", -1))

	var split: BoxContainer
	if wide:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 18 if full else 14)
		hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		split = hb
	else:
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 12)
		split = vb
	hud.modal_vb.add_child(split)

	# Left pane: large readable letter list
	var left_pc := PanelContainer.new()
	left_pc.add_theme_stylebox_override("panel", UIKit.box(UIKit.FIELD, 16, 12, 12, UIKit.LINE))
	if wide:
		left_pc.custom_minimum_size = Vector2(360 if full else 256, 620 if full else 330)
	var left_vb := VBoxContainer.new()
	left_vb.add_theme_constant_override("separation", 8)
	left_pc.add_child(left_vb)
	split.add_child(left_pc)

	if list.is_empty():
		var empty_l := UIKit.label("В этом разделе пока нет писем.", 19 if full else 16, UIKit.MUTED)
		empty_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		left_vb.add_child(empty_l)
	else:
		for entry in list:
			var eid: int = int(entry.get("id", -1))
			var st_code: String = str(entry.get("status", "active"))
			var badge_ic: String = "📋 " if str(entry.get("kind", "")) == "story" else "🔔 "
			if st_code == "done": badge_ic = "✅ "
			elif st_code == "declined": badge_ic = "✖ "
			elif st_code == "expired": badge_ic = "⌛ "
			elif st_code == "active" and str(entry.get("kind", "")) == "problem": badge_ic = "⏳ "
			var btn_txt: String = badge_ic + str(entry.get("header", entry.get("title", "Письмо")))
			var lb: Button = hud.btn(btn_txt, func(): render(hud, sim, eid, active_tab), "on" if eid == selected_id else "card")
			lb.alignment = HORIZONTAL_ALIGNMENT_LEFT
			lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lb.add_theme_font_size_override("font_size", 19 if full else 16)
			lb.custom_minimum_size = Vector2(220, 70 if full else 56)
			left_vb.add_child(lb)

	# Right pane: Large-print Polaroid letter card
	var right_pc := PanelContainer.new()
	var card_sb := UIKit.box(Color("#f4f7f2"), 18, 28 if full else 18, 24 if full else 16, Color("#bfd1c7"))
	right_pc.add_theme_stylebox_override("panel", card_sb)
	right_pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var right_vb := VBoxContainer.new()
	right_vb.add_theme_constant_override("separation", 16 if full else 10)
	right_pc.add_child(right_vb)
	split.add_child(right_pc)

	if sel_item.is_empty():
		var all_ok := UIKit.label("Новых писем нет. План развития больницы доступен на вкладке «Все этапы».", 22 if full else 18, UIKit.MUTED)
		all_ok.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right_vb.add_child(all_ok)
		hud.modal_done()
		return
	if int(sel_item.id) == POACH_ID and offer:
		offer.seen = true
		_render_poach(hud, sim, right_vb, offer)
		hud.modal_done()
		return

	var head_hb := HBoxContainer.new()
	head_hb.add_theme_constant_override("separation", 24 if full else 16)
	right_vb.add_child(head_hb)

	var polaroid := PolaroidPortrait.new(
		str(sel_item.get("role", "doctor")),
		str(sel_item.get("sender", "")),
		1.42 if full else 1.0
	)
	head_hb.add_child(polaroid)

	var who_vb := VBoxContainer.new()
	who_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	who_vb.add_theme_constant_override("separation", 5 if full else 3)
	head_hb.add_child(who_vb)

	var is_story: bool = str(sel_item.get("kind", "")) == "story"
	var kind_tag: String = "СЮЖЕТНАЯ МИССИЯ ОТКРЫТИЯ ОТДЕЛЕНИЙ" if is_story else "ОБРАЩЕНИЕ СОТРУДНИКА КЛИНИКИ"
	var kind_label := UIKit.label(kind_tag, 16 if full else 13, UIKit.WARNING if is_story else UIKit.ACCENT, true)
	kind_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	who_vb.add_child(kind_label)
	var s_name := UIKit.label(str(sel_item.get("sender", "")), 34 if full else 24, UIKit.TEXT, true)
	s_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	who_vb.add_child(s_name)
	var s_rank := UIKit.label(str(sel_item.get("rank", "")) + "  ·  «" + str(sel_item.get("title", "")) + "»", 22 if full else 18, UIKit.ACCENT, true)
	s_rank.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	who_vb.add_child(s_rank)

	# Large quote box
	var quote_pc := PanelContainer.new()
	quote_pc.add_theme_stylebox_override("panel", UIKit.box(Color.WHITE, 14, 24 if full else 14, 20 if full else 11, UIKit.LINE))
	var quote_lbl := UIKit.label("«" + str(sel_item.get("quote", "")) + "»", 24 if full else 17, UIKit.TEXT)
	quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quote_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quote_pc.add_child(quote_lbl)
	right_vb.add_child(quote_pc)

	# Large Task & Progress block
	var task_pc := PanelContainer.new()
	task_pc.add_theme_stylebox_override("panel", UIKit.box(Color("#edf3ee"), 14, 20 if full else 12, 16 if full else 10, Color("#c7d8ce")))
	var task_box := VBoxContainer.new()
	task_box.add_theme_constant_override("separation", 8)
	task_pc.add_child(task_box)
	right_vb.add_child(task_pc)

	var t_head := UIKit.label("🎯 Задача: " + str(sel_item.get("task", "")), 25 if full else 18, UIKit.TEXT, true)
	t_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	task_box.add_child(t_head)

	var prog_v: int = int(sel_item.get("progress", 0))
	var targ_v: int = maxi(1, int(sel_item.get("target", 1)))
	var unit_s: String = str(sel_item.get("unit", ""))
	var meter := ProgressBar.new()
	meter.max_value = targ_v
	meter.value = mini(prog_v, targ_v)
	meter.show_percentage = false
	meter.custom_minimum_size.y = 16 if full else 10
	meter.add_theme_stylebox_override("background", UIKit.box(Color("#d5dfd9"), 8, 0, 0))
	meter.add_theme_stylebox_override("fill", UIKit.box(UIKit.ACCENT, 8, 0, 0))
	task_box.add_child(meter)

	var due_d: int = int(sel_item.get("due_day", -1))
	var due_str: String = "Без ограничения по времени (сюжетный этап)"
	if due_d > 0:
		var rem_d: int = maxi(0, due_d - int(sim.S.get("day", 0)))
		due_str = ("%d дн." % int(sel_item.get("days", rem_d))) if str(sel_item.get("status", "")) == "pending_accept" else ("осталось %d дн." % rem_d)
	var meta_lbl := UIKit.label("Выполнение: %d из %d%s    ·    Срок исполнения: %s" % [prog_v, targ_v, unit_s, due_str], 19 if full else 15, UIKit.MUTED, true)
	meta_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	task_box.add_child(meta_lbl)

	# Rewards & Unlocked Departments
	var rew_lbl := UIKit.label("🏆 Награды: " + LevelMissions.reward_summary(sim, sel_item), 21 if full else 16, UIKit.ACCENT, true)
	rew_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right_vb.add_child(rew_lbl)

	var unl_rooms: Array = sel_item.get("unlock_rooms", [])
	if not unl_rooms.is_empty():
		var unl_flow := HFlowContainer.new()
		unl_flow.add_theme_constant_override("h_separation", 10)
		unl_flow.add_theme_constant_override("v_separation", 8)
		for rk in unl_rooms:
			var rks: String = str(rk)
			if not sim.D.rooms.has(rks): continue
			var pill := PanelContainer.new()
			pill.add_theme_stylebox_override("panel", UIKit.box(UIKit.ACCENT_SOFT, 11, 14, 8, Color("#9ecbb9")))
			pill.add_child(UIKit.label("🔓 Откроет кабинет: «" + str(sim.drm(rks).name) + "»", 19 if full else 15, UIKit.ACCENT, true))
			unl_flow.add_child(pill)
		right_vb.add_child(unl_flow)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(spacer)

	var act_hb := HFlowContainer.new()
	act_hb.alignment = FlowContainer.ALIGNMENT_CENTER
	act_hb.add_theme_constant_override("h_separation", 12)
	act_hb.add_theme_constant_override("v_separation", 8)
	right_vb.add_child(act_hb)

	var cur_status: String = str(sel_item.get("status", "active"))
	var cur_id: int = int(sel_item.get("id", -1))
	var btn_sz := Vector2(230, 60) if full else Vector2(158, 50)
	var btn_fs: int = 22 if full else 18
	if active_tab == "inbox" and cur_status == "pending_accept":
		var b_acc: Button = hud.btn("✔ Принять задачу", func():
			LevelMissions.accept_letter(sim, cur_id)
			render(hud, sim, cur_id, "inbox"), "grn")
		b_acc.custom_minimum_size = btn_sz
		b_acc.add_theme_font_size_override("font_size", btn_fs)
		var b_dec: Button = hud.btn("✖ Отказать", func():
			LevelMissions.decline_letter(sim, cur_id)
			render(hud, sim, -1, "inbox"), "red")
		b_dec.custom_minimum_size = btn_sz
		b_dec.add_theme_font_size_override("font_size", btn_fs)
		act_hb.add_child(b_acc)
		act_hb.add_child(b_dec)
	elif active_tab == "inbox":
		var b_go: Button = hud.btn("К строительству", func():
			hud.game.resume_level()
			hud.show_rooms(), "grn")
		b_go.custom_minimum_size = Vector2(290 if full else 180, btn_sz.y)
		b_go.add_theme_font_size_override("font_size", btn_fs)
		var b_ok: Button = hud.btn("Продолжить игру", func(): hud.game.resume_level(), "teal")
		b_ok.custom_minimum_size = btn_sz
		b_ok.add_theme_font_size_override("font_size", btn_fs)
		act_hb.add_child(b_go)
		act_hb.add_child(b_ok)
	else:
		var st_human := "✅ Выполнено" if cur_status == "done" else ("✖ Отклонено" if cur_status == "declined" else "⌛ Срок истёк")
		act_hb.add_child(UIKit.label(st_human, 22 if full else 17, UIKit.ACCENT if cur_status == "done" else UIKit.MUTED, true))

	hud.modal_done()


static func _render_poach(hud, sim, content: VBoxContainer, offer: Dictionary) -> void:
	var worker = sim.staff_by_id(offer.staff_id)
	var head_hb := HBoxContainer.new()
	head_hb.add_theme_constant_override("separation", 18)
	content.add_child(head_hb)
	var w_role: String = str(worker.type) if worker else "doctor"
	var w_var: int = StaffProfiles.portrait_variant(worker) if worker else -1
	head_hb.add_child(PolaroidPortrait.new(w_role, str(offer.staff_name), 1.05, w_var))
	var head_vb := VBoxContainer.new()
	head_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	head_vb.add_theme_constant_override("separation", 6)
	head_hb.add_child(head_vb)
	var title := UIKit.label(str(offer.staff_name), 26, UIKit.TEXT, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head_vb.add_child(title)
	var left := maxi(0, int(offer.due) - int(sim.S.day))
	var info := "%s предлагает сотруднику перейти к ним. %s" % [offer.rival, TycoonSystems.poach_coverage(sim, offer)]
	var detail := UIKit.label(info, 17, UIKit.TEXT)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head_vb.add_child(detail)
	var busy: bool = worker != null and sim.staff_engaged(worker)
	var time := "До ответа %d дн." % left if left > 0 else "Срок истёк. Сотрудник закончит текущую процедуру перед уходом."
	hud.row(time, [
		hud.btn("Удержать за $%d" % int(offer.cost), func():
			TycoonSystems.retain_poached_staff(sim)
			render(hud, sim), "grn", sim.S.money < int(offer.cost)),
		hud.btn("Отпустить за $%d" % int(offer.comp), func():
			TycoonSystems.release_poached_staff(sim)
			render(hud, sim), "red", busy),
	], "Сотрудник занят пациентом. Дождитесь конца процедуры, чтобы отпустить его." if busy else "", content)

static func _render_stages_roadmap(hud, sim, st: Dictionary, full: bool) -> void:
	var lv: int = clampi(int(sim.S.get("lv", 0)), 0, LevelMissions.LEVEL_ARCS.size() - 1)
	var arc: Array = LevelMissions.LEVEL_ARCS[lv]
	var cur_stage: int = int(st.get("stage", 0))
	var g: Dictionary = sim.L().goals

	var summary_pc := PanelContainer.new()
	summary_pc.add_theme_stylebox_override("panel", UIKit.box(UIKit.WARNING_SOFT, 14, 18, 12, Color("#e4cca0")))
	var sum_lbl := UIKit.label(
		"🎯 Главные цели уровня «%s»:   Вылечить %d/%d пац.   ·   Баланс $%d / $%d   ·   Репутация %d / %d" % [
			str(sim.L().name), int(sim.S.cured), int(g.cured), int(sim.netCash()), int(g.money), roundi(sim.S.rep), int(g.rep)
		],
		21 if full else 17, UIKit.TEXT, true
	)
	sum_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary_pc.add_child(sum_lbl)
	hud.modal_vb.add_child(summary_pc)

	for idx in arc.size():
		var step_d: Dictionary = arc[idx]
		var is_done: bool = cur_stage > idx
		var is_cur: bool = cur_stage == idx
		var bg_c: Color = Color("#eaf5ef") if is_done else (Color("#ffffff") if is_cur else Color("#f1f2ec"))
		var br_c: Color = UIKit.ACCENT if is_cur else UIKit.LINE
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", UIKit.box(bg_c, 16, 20, 16, br_c))
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 6)
		card.add_child(vb)

		var badge: String = "✅ ВЫПОЛНЕНО" if is_done else ("⏳ ТЕКУЩИЙ ЭТАП" if is_cur else "🔒 СЛЕДУЮЩИЙ ЭТАП")
		var title_l := UIKit.label("Этап %d/3 · %s   [%s]" % [idx + 1, str(step_d.title), badge], 23 if full else 19, UIKit.ACCENT if (is_done or is_cur) else UIKit.MUTED, true)
		title_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(title_l)

		var q_l := UIKit.label("%s (%s): «%s»" % [str(step_d.sender), str(step_d.rank), str(step_d.quote)], 19 if full else 16, UIKit.TEXT)
		q_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(q_l)

		var rnames := PackedStringArray()
		for rk in step_d.get("unlock", []):
			var rks: String = str(rk)
			if sim.L().rooms.has(rks) and sim.D.rooms.has(rks):
				rnames.append("«" + str(sim.drm(rks).name) + "»")
		var task_str := "Задача: %s   ·   Награда: +$%d, +%d реп.%s" % [
			str(step_d.task), int(step_d.cash), int(step_d.rep),
			("   ·   🔓 Откроет: " + ", ".join(rnames)) if not rnames.is_empty() else ""
		]
		var t_l := UIKit.label(task_str, 19 if full else 16, UIKit.ACCENT if is_cur else UIKit.MUTED, true)
		t_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vb.add_child(t_l)
		hud.modal_vb.add_child(card)
