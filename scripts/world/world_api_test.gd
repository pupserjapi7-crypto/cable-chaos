extends Node
## Headless API + build test for DataCenter. Run:
## godot --headless --path . res://scenes/world/world_api_test.tscn

var _world: DataCenter
var _fails: Array[String] = []
var _frames := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		push_error("[WAPI] FAIL: " + msg)


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var scene: PackedScene = load("res://scenes/world/data_center.tscn")
	_world = scene.instantiate() as DataCenter
	add_child(_world)
	var build_ms := Time.get_ticks_msec() - t0
	var counts_initial := _count_nodes(_world)
	print("[WAPI] instance ready, build+instantiate ms=", build_ms, " initial nodes=", counts_initial["total"], " labels=", counts_initial["label3d"], " mmi=", counts_initial["mmi"], " lights=", counts_initial["lights"], " meshes=", counts_initial["mesh"])
	_check(int(counts_initial["lights"]) <= 36, "base lights <= 36 (got %d)" % int(counts_initial["lights"]))
	_check(int(counts_initial["label3d"]) <= 240, "base Label3D <= 240 (got %d)" % int(counts_initial["label3d"]))

	_check(_world.is_in_group("world"), "world group")
	_check(ConfigDB.total_racks == 77, "77 racks in config")
	_check(ConfigDB.total_ports == 640, "640 ports in config")

	# --- Orientation API ---
	for pid in range(1, 7):
		var st := _world.get_spawn_transform(pid)
		_check(st.origin.z > 16.0 and st.origin.y > 0.0, "spawn transform peer %d" % pid)
	_check(_world.get_spawn_transform(1).origin.is_equal_approx(Vector3(-2.0, 0.1, 17.2)), "spawn peer1 exact")
	_check(_world.get_shop_terminal_position().is_equal_approx(Vector3(-4.9, 1.2, 18.3)), "shop terminal pos")
	_check(_world.get_console_position().is_equal_approx(Vector3(-10.0, 1.2, 18.6)), "console pos")
	_check(_world.get_robot_dock(0).is_equal_approx(Vector3(7.5, 0.0, 17.4)), "dock 0")
	_check(_world.get_robot_dock(5).is_equal_approx(Vector3(14.0, 0.0, 17.4)), "dock 5")

	# --- Rows / racks / ports ---
	_check(_world.get_row_center("A").is_equal_approx(Vector3(-17.7, 0.0, -14.0)), "row A center")
	_check(_world.get_row_center("T").is_equal_approx(Vector3(17.7, 0.0, 6.0)), "row T center")
	_check(_world.get_row_sign_position("A").is_equal_approx(Vector3(-17.7, 4.9, -12.65)), "row A sign")
	_check(_world.get_rack_transform("AA").origin.is_equal_approx(Vector3(-17.7 - 1.965, 0.0, -14.0)), "rack AA transform")
	_check(_world.get_rack_transform("HA").origin.is_equal_approx(Vector3(17.7 - 1.31, 0.0, -9.0)), "rack HA 3-sub offset")
	_check(_world.get_rack_transform("P").origin == Vector3.ZERO or _world.get_rack_transform("PA").origin.x > 15.0, "rack PA")
	_check(_world.get_rack_transform("ZZ") == Transform3D.IDENTITY, "unknown rack fallback identity")
	var front := _world.get_rack_front_position("KB")
	var kbt := _world.get_rack_transform("KB")
	_check(is_equal_approx(front.z, kbt.origin.z + 0.475 + 1.25) and is_equal_approx(front.y, 0.0), "rack front position")
	_check(_world.get_rack_tray_anchor("KB").is_equal_approx(Vector3(kbt.origin.x, 3.35, -4.0 - 0.12)), "tray anchor")
	_check(_world.get_rack_sign_position("KB").is_equal_approx(Vector3(kbt.origin.x, 2.0, kbt.origin.z + 0.49)), "rack sign pos")
	var p0 := _world.get_port_transform("AA", 0)
	_check(p0.origin.is_equal_approx(Vector3(-19.665 - 0.24, 1.16, -14.0 + 0.505)), "port AA 0 transform")
	var p7 := _world.get_port_transform("AA", "AA-P08")
	_check(p7.origin.is_equal_approx(Vector3(-19.665 + 0.24, 1.16 + 3 * 0.125, -14.0 + 0.505)), "port AA-P08 transform")
	var p12 := _world.get_port_transform("PA", 11)
	_check(is_equal_approx(p12.origin.y, 1.16 + 5 * 0.125), "12 port y")
	_check(_world.get_rack_port_positions("CD").size() == 6, "C row 6 ports")
	_check(_world.get_rack_port_positions("PA").size() == 12, "P row 12 ports")

	# Count unique racks across 20 rows.
	var ids := {}
	for r in ConfigDB.get_row_ids():
		var rids := ConfigDB.get_rack_ids_in_row(r)
		_check(rids.size() == (3 if str(r) in ["H", "N", "S"] else 4), "subrack count row " + str(r))
		for rid in rids:
			ids[str(rid)] = true
			_check(str(rid).length() == 2, "rack id len " + str(rid))
	_check(ids.size() == 77, "77 unique racks")

	# --- Pile ---
	_check(_world.get_pile_center().is_equal_approx(Vector3(0, 0, 11.0)), "pile center")
	_check(_world.get_pile_size().is_equal_approx(Vector3(12.4, 1.0, 4.6)), "pile size")
	var rng := RandomNumberGenerator.new()
	rng.seed = 123
	var rng2 := RandomNumberGenerator.new()
	rng2.seed = 123
	for i in range(5):
		_check(_world.get_pile_sample_point(rng).is_equal_approx(_world.get_pile_sample_point(rng2)), "pile deterministic")

	# --- Scanner ---
	_world.set_scanner_target("KB", true)
	_check(_world.get_scanner_target() == "KB", "scanner target set")
	_world.set_scanner_target("NOPE", true)
	_check(_world.get_scanner_target() == "", "scanner ignores invalid")
	_world.set_scanner_target("KB", true)
	_world.set_scanner_target("", false)
	_check(_world.get_scanner_target() == "", "scanner cleared")

	# --- Walkability / paths ---
	_check(_world.is_walkable(0.0, 17.2), "spawn walkable")
	_check(not _world.is_walkable(5.9, -4.0), "rack center blocked")
	_check(not _world.is_walkable(0.0, 11.0), "heap center blocked")
	_check(_world.is_walkable(-11.8, 0.0), "aisle walkable")
	_check(not _world.is_walkable(-10.0, 19.2), "console blocked")
	var heap_edge := Vector3(0.0, 0.0, 16.0)
	var from_dock := _world.get_robot_dock(0)
	var path0 := _world.find_path(from_dock, heap_edge)
	_check(path0.size() >= 2, "path dock -> heap edge")
	print("[WAPI] dock->south heap path points=", path0.size())
	var path_north := _world.find_path(from_dock, Vector3(0, 0, 7.5))
	_check(path_north.size() >= 3, "path dock -> north of heap")
	print("[WAPI] dock->north heap path points=", path_north.size())
	var reachable := 0
	var total := 0
	for rid in ids.keys():
		total += 1
		var fp := _world.get_rack_front_position(str(rid))
		_check(_world.is_walkable(fp.x, fp.z), "rack front walkable " + str(rid))
		var p := _world.find_path(from_dock, fp)
		if p.size() >= 1:
			reachable += 1
		else:
			_fails.append("no path dock -> " + str(rid))
	_check(reachable == total, "all rack fronts reachable (%d/%d)" % [reachable, total])
	print("[WAPI] reachable rack fronts=", reachable, "/", total)

	# --- get_rack_interaction ---
	GameState.reset_state()
	var e := _world.get_rack_interaction(Vector3(0.0, 6.5, 17.0), Vector3(0, 0, -1), 30.0)
	_check(not e.hit and e.kind == "none", "empty ray none")
	var kbt2 := _world.get_rack_transform("KB")
	var origin := Vector3(kbt2.origin.x, 1.45, kbt2.origin.z + 2.5)
	var hit := _world.get_rack_interaction(origin, Vector3(0, 0, -1), 4.0)
	print("[WAPI] rack interaction KB: ", hit)
	_check(hit.hit and hit.kind == "rack" and hit.rack_id == "KB", "interaction hits KB")
	_check(is_equal_approx(hit.distance, 2.5 - 0.475), "interaction distance KB")
	# loose cable detection
	var rack_kb: RackData = GameState.racks["KB"]
	var first_cable := -1
	for c in GameState.cables.values():
		if c.target_rack_id == "KB":
			if first_cable < 0:
				first_cable = c.id
			GameState.hold_cable(c.id, 1)
			GameState.plug_cable(c.id, "KB")
	_check(first_cable > 0 and rack_kb.is_full(), "KB plugged full for loose test")
	GameState.loosen_cable(first_cable)
	var port_world := _world.get_port_transform("KB", 0).origin
	var ray_o := Vector3(port_world.x, port_world.y, port_world.z + 2.5)
	var lh := _world.get_rack_interaction(ray_o, Vector3(0, 0, -1), 4.0)
	print("[WAPI] loose interaction: ", lh)
	_check(lh.hit and lh.kind == "loose" and lh.loose_cable_id == first_cable, "loose cable detected")
	# far away
	var far := _world.get_rack_interaction(Vector3(kbt2.origin.x, 1.45, kbt2.origin.z + 2.5), Vector3(0, 0, -1), 1.0)
	_check(not far.hit, "out of range none")

	# --- State visuals smoke: dust/heat/completion & events ---
	GameState.set_rack_dust("KB", 0.9)
	GameState.set_rack_heat("KB", 0.95)
	GameState.add_money(100000.0)
	Events.rack_cleaned.emit("KB", 0.2)
	Events.rack_vented.emit("KB", 0.2)
	Events.upgrade_purchased.emit("green_oases", 1)
	for q in [0, 1, 2]:
		GameState.set_setting("graphics_quality", q)
		_world._on_settings_changed()
	GameState.set_setting("colorblind", true)
	_world._on_settings_changed()

	# Row completion wave + hall wave smoke.
	var row_ids := ConfigDB.get_row_ids()
	print("[WAPI] completing row A to test wave visuals...")
	for rid in ConfigDB.get_rack_ids_in_row("A"):
		for c in GameState.cables.values():
			if c.target_rack_id == str(rid):
				if c.state == GameTypes.CableState.TANGLED:
					GameState.hold_cable(c.id, 1)
				GameState.plug_cable(c.id, str(rid))
	_check(bool(GameState.row_completed.get("A", false)), "row A completed")
	print("[WAPI] row A complete, hall_online=", GameState.hall_online)

	# --- Complete the whole hall: hall online wave + steady online visuals ---
	print("[WAPI] completing all remaining cables for hall online test...")
	for c in GameState.cables.values():
		if c.target_rack_id == "KB":
			continue
		if c.state == GameTypes.CableState.TANGLED:
			GameState.hold_cable(c.id, 1)
		if not c.is_attached():
			GameState.plug_cable(c.id, c.target_rack_id)
	_check(GameState.hall_online, "hall_online after filling all cables")
	_check(GameState.rows_completed_count == 20, "20 rows latched complete")
	_check(GameState.sorted_count == ConfigDB.total_ports, "sorted_count == 640")
	_check(_world._visuals._online, "visuals online state started")
	var counts := _count_nodes(_world)
	print("[WAPI] after full: nodes=", counts["total"], " labels=", counts["label3d"], " mmi=", counts["mmi"], " lights(incl temp)=", counts["lights"], " sorted=", GameState.sorted_count, " mbps=", snappedf(GameState.mbps, 0.01))
	print("[WAPI] dynamic children=", _world._visuals.get_child_count())

	_frames = 0


func _count_nodes(n: Node) -> Dictionary:
	var d := {"total": 0, "label3d": 0, "mmi": 0, "lights": 0, "mesh": 0}
	_walk_count(n, d)
	return d


func _walk_count(n: Node, d: Dictionary) -> void:
	d["total"] = int(d["total"]) + 1
	if n is Label3D:
		d["label3d"] = int(d["label3d"]) + 1
	if n is MultiMeshInstance3D:
		d["mmi"] = int(d["mmi"]) + 1
	if n is Light3D:
		d["lights"] = int(d["lights"]) + 1
	if n is MeshInstance3D:
		d["mesh"] = int(d["mesh"]) + 1
	for c in n.get_children():
		_walk_count(c, d)


func _process(_delta: float) -> void:
	_frames += 1
	if _frames == 20:
		# Let visual waves/fx tick a bit.
		print("[WAPI] ticking animation frames ok, active_waves=", _world._visuals._active_waves.size(), " hall_wave_active=", _world._visuals._hall_wave_active)
	if _frames >= 40:
		# Reset must clear online state and waves.
		if _frames == 40:
			GameState.start_new_game()
			_check(not _world._visuals._online and not _world._visuals._hall_wave_active, "reset clears online visuals")
			_check(_world._visuals._active_waves.is_empty(), "reset clears active waves")
			_check(GameState.sorted_count == 0, "reset clears sorted count")
		if _fails.is_empty():
			print("[WAPI] ALL TESTS PASSED")
		else:
			print("[WAPI] FAILURES (%d):" % _fails.size())
			for f in _fails:
				print("   - ", f)
		get_tree().quit(0 if _fails.is_empty() else 1)
