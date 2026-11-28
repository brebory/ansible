extends GutTest

## Headless GUT test suite for Ansible's BattleEngine and DrifterRoster.
## Run via: godot --headless --path client -s res://addons/gut/gut_cmdln.gd -gexit


func test_initialization_and_turn_order() -> void:
	var eng := BattleEngine.new()
	eng.init_default_battle("t1", 2026)
	assert_eq(eng.state["combatants"].size(), 6, "3v3 default encounter has 6 combatants")
	assert_eq(eng.get_active_combatant_id(), "drifter_vega", "Vega (speed 16) acts first")
	assert_gte(DrifterRoster.PALETTE_PRESETS.size(), 3, "At least 3 recolorable shader presets available")


func test_marked_and_burn_pipeline() -> void:
	var eng := BattleEngine.new()
	eng.init_default_battle("t2", 42)

	var r1 := eng.step_turn({
		"actor_id": "drifter_vega",
		"skill_id": "deadeye_mark",
		"target_id": "enemy_deadeye",
	})
	assert_true(bool(r1["ok"]), "Vega Bounty Mark succeeds")
	var deadeye := eng.get_combatant("enemy_deadeye")
	var has_mark := false
	for s in deadeye["statuses"]:
		if String(s["kind"]) == "marked":
			has_mark = true
	assert_true(has_mark, "Bounty Mark applies 'marked' status to Redline Kid")

	var r2 := eng.step_turn({
		"actor_id": "drifter_syl",
		"skill_id": "holo_lasso",
		"target_id": "enemy_deadeye",
	})
	assert_true(bool(r2["ok"]), "Syl Holo-Lasso succeeds on Marked target")
	var marked_triggered := false
	for ev in r2["events"]:
		if String(ev.get("type", "")) == "damage_dealt" and bool(ev.get("marked_bonus", false)):
			marked_triggered = true
	assert_true(marked_triggered, "Marked target receives +35% marked_bonus damage")


func test_full_deterministic_battle() -> void:
	var run_sim := func(seed_val: int) -> Array:
		var eng := BattleEngine.new()
		eng.init_default_battle("det", seed_val)
		var driver := AutoPlaytestDriver.new()
		driver.enabled = true
		for _turn in range(50):
			if String(eng.state["outcome"]) != "ongoing":
				break
			var active := eng.get_combatant(eng.get_active_combatant_id())
			var act := {}
			if String(active["faction"]) == "player":
				act = driver.choose_demo_action(eng, active)
			var res := eng.step_turn(act)
			assert_true(bool(res["ok"]), "Step ok on round %d (%s)" % [int(eng.state["round"]), String(active["id"])])
		var total_hp := 0
		for p in eng.get_living_by_faction("player"):
			total_hp += int(p["hp"])
		driver.free()
		return [String(eng.state["outcome"]), int(eng.state["round"]), total_hp]

	var a: Array = run_sim.call(2026)
	var b: Array = run_sim.call(2026)
	assert_eq(a, b, "Battle simulation is 100% deterministic across runs")
	assert_eq(a[0], "victory", "AutoPlaytestDriver clears the default outlaw gang (outcome=%s)" % a[0])
