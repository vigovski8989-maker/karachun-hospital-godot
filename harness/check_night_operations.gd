extends "res://harness/check_expansion.gd"

func _run() -> void:
	_booking()
	_roster_and_round()
	_discipline_and_service()
	_city_referral()
	print("NIGHT_OPERATIONS_CHECK: ", "OK" if failures == 0 else "%d errors" % failures)
	quit(0 if failures == 0 else 1)

func _booking() -> void:
	var sim := fresh(8)
	var theatre := build(sim, "surgery")
	var ward := build(sim, "ward")
	if theatre.is_empty() or ward.is_empty(): return
	assign(sim, ward, "nurse")
	var lead := assign(sim, theatre, "doctor")
	for post in Sim.Theatre.posts(sim, theatre): assign(sim, post, sim.drm(post.type).staff)
	var patient: Dictionary = sim.spawnPatient()
	var other: Dictionary = sim.spawnPatient()
	for p in [patient, other]:
		p.need = "surgery"
		p.health = 95.0
		p.state = "queue"
		p.room = theatre.id
		theatre.queue.append(p.id)
	check(sim._call_patient(patient, theatre), "operating team admitted the first patient")
	check(patient.get("post_booking") == ward.id, "admission reserves the exact staffed bed")
	var other_bed = Sim.Beds.available(sim, theatre, 95.0)
	check(other_bed != null and other_bed.get("bed_parent") == ward.id, "reservation leaves the other physical bed available")
	if other_bed == null: return
	other.post_booking = other_bed.id
	check(Sim.Beds.available(sim, theatre, 95.0) == null, "two distinct reservations consume the two staffed beds")
	other.erase("post_booking")
	check(sim.start_recovery(patient, theatre, lead), "successful surgery starts recovery")
	check(Sim.Transport.destination(sim, patient) == ward, "the stretcher targets the reserved bed")
	sim = restore(sim)
	patient = sim.pat_by_id(patient.id)
	check(Sim.Beds.reserved(sim, patient).id == ward.id, "bed reservation survives save and load")
	sim.die(patient, "fixture")
	check(Sim.Beds.booked_for(sim, sim.room_by_id(ward.id)) == null, "death releases reservation")
	_parallel_beds()

func _parallel_beds() -> void:
	var sim := fresh(1)
	var ward := build(sim, "ward")
	if ward.is_empty(): return
	var nurse := assign(sim, ward, "nurse")
	var slots := sim.v25Group(ward)
	check(slots.size() == 2 and sim.staffReady(slots.back()), "a ward nurse can cover both physical beds")
	if slots.size() != 2: return
	var other: Dictionary = slots.back()
	for slot in slots:
		var p: Dictionary = sim.spawnPatient()
		p.dis = "pocketwinter"
		p.need = "ward"
		p.known = true
		p.cert = 1.0
		p.wcDone = true
		p.room = slot.id
		p.state = "queue"
		slot.queue.append(p.id)
		check(sim._call_patient(p, slot), "a patient can approach each bed in parallel")
	check(ward.busy != null and other.busy != null and other.busy != ward.busy, "both beds serve independent patients")
	check(sim.treatment_staff(other) == nurse, "there is a single ward nurse")
	var id: int = other.id
	for frame in 1100:
		sim.update(.05)
		if sim.S.pats.all(func(p): return p.state == "treat"): break
	check(sim.S.pats.size() == 2 and sim.S.pats.all(func(p): return p.state == "treat"), "both patients reach their own beds")
	sim = restore(sim)
	other = sim.room_by_id(id)
	check(other != null and other.busy != null and sim.v25Group(other).size() == 2, "both places survive reload")

func _roster_and_round() -> void:
	var sim := fresh(8)
	var gp := build(sim, "gp")
	var ward := build(sim, "ward")
	var surgery := build(sim, "surgery")
	if gp.is_empty() or ward.is_empty() or surgery.is_empty(): return
	var day_doctor := assign(sim, gp, "doctor")
	var surgeon := assign(sim, surgery, "doctor")
	assign(sim, ward, "nurse")
	day_doctor.night_mode = "day"
	surgeon.night_mode = "night"
	sim.S.use_roster = true
	sim.S.t = 20.0
	sim.S.day = 2
	tick(sim, 3.0)
	check(day_doctor.state in Sim.Duty.STATES and not sim.staffReady(gp), "day staff walk out at night and cannot accept cases")
	check(surgeon.state == "work", "the selected surgeon stays on duty")
	var patient: Dictionary = sim.spawnPatient()
	patient.health = 80.0
	patient.state = "treat"
	patient.need = "ward"
	patient.room = ward.id
	patient.t = 0.0
	patient.post_booking = ward.id
	patient.postop = {"type": "surgery", "tier": 0, "doctor": surgeon.id}
	var bedside := sim.spotPatient(ward)
	patient.x = float(bedside.x)
	patient.y = float(bedside.y)
	ward.busy = patient.id
	ward.queue.append(patient.id)
	check(Sim.Duty.hold_for_round(sim, patient, ward), "overnight postoperative patient awaits the morning round")
	surgeon.x = float(bedside.x)
	surgeon.y = float(bedside.y)
	tick(sim, 22.0)
	check(day_doctor.state not in Sim.Duty.STATES, "day-shift doctor returns in the morning")
	tick(sim, 10.0)
	check(int(surgeon.get("rounds", 0)) == 1 and patient.get("healed", false),
		"profile doctor completes a single physical visit and patient is discharged: %s %s %s %s %s %s %s" % [
			surgeon.state, patient.state, patient.get("round_due"), surgeon.get("round_end"),
			Vector2(surgeon.x, surgeon.y), surgeon.path, surgeon.get("rounds")])

func _discipline_and_service() -> void:
	var sim := fresh(8)
	var lounge := build(sim, "staffroom")
	var lab := build(sim, "lab")
	var machine := build(sim, "xray")
	if lounge.is_empty() or lab.is_empty() or machine.is_empty(): return
	var nurse := assign(sim, lab, "nurse")
	assign(sim, machine, "doctor").skill = 42
	nurse.skill = 82
	var drinking_spot := sim.restSpot(lounge, nurse)
	nurse.x = float(drinking_spot.x)
	nurse.y = float(drinking_spot.y)
	check(Sim.Duty.start_incident(sim, nurse, "toast"), "incident uses a reachable lounge location")
	Sim.Duty.update_staff(sim, nurse, .2)
	check(Sim.Duty.rating(nurse) == 82 and nurse.get("misconduct"), "caught alcohol use reduces professional rating")
	TycoonSystems.maybe_trigger_rival_event(sim)
	check(not sim.S.get("poach_offer"), "rivals pass over a disciplined nurse whose weighted score is too low")
	var payroll := int(nurse.salary) + int(sim.staff_by_id(machine.staff).salary)
	check(Sim.Duty.fine(sim, nurse) and not Sim.Duty.fine(sim, nurse), "the same incident can only be fined once")
	Sim.Duty.update_staff(sim, nurse, .2)
	check(not nurse.get("misconduct") and Sim.Duty.rating(nurse) == 82, "same scene cannot register another offense after a fine")
	var deduction: int = nurse.pay_deduction
	sim.S.day = 30
	sim.onDay()
	check(int(sim.S.get("last_ledger", {}).get("salary", 0)) == deduction - payroll and not nurse.has("pay_deduction"),
		"the fine is deducted on payroll once")
	var handy: Dictionary = sim.hire("handyman", 0)
	machine.cond = 85
	machine.planned_service = true
	var spot := sim.spotStaff(machine)
	handy.x = float(spot.x)
	handy.y = float(spot.y)
	sim.updHandy(handy, .05)
	check(sim.service_in_progress(machine) and not sim.staffReady(machine), "planned service temporarily takes the idle machine offline")
	for frame in 280: sim.updHandy(handy, .05)
	check(float(machine.cond) == 100 and not sim.service_in_progress(machine), "preventive servicing restores the machine")

func _city_referral() -> void:
	var sim := fresh(4)
	var pharmacy := build(sim, "pharmacy")
	if pharmacy.is_empty(): return
	assign(sim, pharmacy, "nurse")
	sim.S.rep = 500.0
	check(Sim.City.select(sim, "planned"), "established clinic can choose a city profile")
	sim.S.day = 5
	Sim.City.tick(sim)
	Sim.City.tick(sim)
	check(sim.S.pats.size() == 1, "city referrals arrive individually")
	if sim.S.pats.is_empty(): return
	var patient: Dictionary = sim.S.pats[0]
	check(patient.get("troupe_episode") == 0 and patient.need == "pharmacy", "first visit belongs to the theatre story")
	Sim.City.on_cured(sim, patient)
	check(sim.S.troupe.episode == 1 and sim.S.troupe.due > sim.S.day, "successful treatment unlocks a later episode")
