extends TestCase

var types := UnitType.load_all()


func _battle() -> Battle:
	var b := Battle.new(BattleMap.new(60, 40), 9)
	for i in 3:
		b.add_unit(BattleUnit.new("p%d" % i, "player", types["infantry_platoon"], Vector2(10 + i * 15, 33)))
	b.add_unit(BattleUnit.new("e", "ai", types["infantry_platoon"], Vector2(30, 5)))
	return b


func _units(b: Battle, ids: Array) -> Array[BattleUnit]:
	var out: Array[BattleUnit] = []
	for id in ids:
		out.append(b.unit_by_id(id))
	return out


func test_draw_front_line_orders_units_along_line() -> void:
	var b := _battle()
	# 선을 오른쪽에서 왼쪽으로 그어도 각 부대는 가까운 자리로 간다.
	var line := Orders.draw_front_line(b, "player", _units(b, ["p0", "p1", "p2"]), PackedVector2Array([Vector2(50, 28), Vector2(5, 28)]))
	check(line.units == ["p2", "p1", "p0"], "선 방향 순서대로: %s" % [line.units])
	check(b.unit_by_id("p0").facing.is_equal_approx(Vector2(0, -1)), "아군 반대쪽(적 쪽)을 바라본다")
	check(b.front_lines.has(line), "전투에 등록된다")


func test_redrawing_moves_units_out_of_old_line() -> void:
	var b := _battle()
	var first := Orders.draw_front_line(b, "player", _units(b, ["p0", "p1"]), PackedVector2Array([Vector2(5, 28), Vector2(50, 28)]))
	var second := Orders.draw_front_line(b, "player", _units(b, ["p0", "p1"]), PackedVector2Array([Vector2(5, 25), Vector2(50, 25)]))
	check(not b.front_lines.has(first), "빈 전선은 지운다")
	check(second.units.size() == 2, "새 전선으로 옮긴다")
	check(second.id != first.id or b.front_lines.size() == 1, "전선 id 가 겹치지 않는다")


func test_individual_move_and_stance_on_line() -> void:
	var b := _battle()
	var units := _units(b, ["p0", "p1"])
	var line := Orders.draw_front_line(b, "player", units, PackedVector2Array([Vector2(5, 28), Vector2(50, 28)]))
	Orders.set_stance(b, units, BattleUnit.Stance.ATTACK)
	check(line.stance == BattleUnit.Stance.ATTACK, "전선 전체를 고르면 전선 태세가 바뀐다")
	Orders.move(units[0], Vector2(3, 3))
	check(units[0].individual and units[0].move_target == Vector2(3, 3), "개별 이동")
	Orders.set_offensive(b, line, PackedVector2Array([Vector2(5, 15), Vector2(50, 15)]))
	check(units[0].move_target == Vector2(3, 3), "개별 명령은 공세선이 덮어쓰지 않는다")
	check((units[1].move_target as Vector2).y == 15.0, "나머지는 공세선으로 간다")


func test_reserves_and_fire_orders() -> void:
	var b := _battle()
	var line := Orders.draw_front_line(b, "player", _units(b, ["p0", "p1"]), PackedVector2Array([Vector2(5, 28), Vector2(50, 28)]))
	Orders.add_reserves(b, line, _units(b, ["p2"]))
	check(line.reserves == ["p2"], "예비대로")
	check(Orders.line_of(b, "p2") == line, "예비대도 그 전선 소속")
	var m := b.add_unit(BattleUnit.new("m", "player", types["mortar_platoon"], Vector2(30, 38)))
	Orders.fire_predicted(m, b.unit_by_id("e"))
	check(m.fire_order == {"mode": "predict", "target": "e"}, "예측 사격 명령")
	Orders.clear_fire(m)
	check(m.fire_order.is_empty(), "사격 해제")


func test_turn_can_be_stepped_by_screen() -> void:
	var b := StageLoader.load_file("res://data/stages/practice.json")
	var c := StageLoader.load_file("res://data/stages/practice.json")
	b.run_turn()
	c.begin_turn()
	while not c.turn_over():
		c.step()
	c.end_turn()
	check(b.state_hash() == c.state_hash(), "화면처럼 틱을 나눠 돌려도 결과가 같다")


func test_place_on_segment_sets_slots_width_and_facing() -> void:
	var b := _battle()
	var units := _units(b, ["p0", "p1"])
	Orders.place_on_segment(units, Vector2(10, 20), Vector2(22, 20))
	var xs: Array = units.map(func(u): return (u.move_target as Vector2).x)
	xs.sort()
	check_near(xs[0], 13.0, "첫 자리")
	check_near(xs[1], 19.0, "둘째 자리")
	check(units[0].tile_count == 6, "선 길이를 부대 수로 나눈 폭")
	check((units[0].arrive_facing as Vector2).is_equal_approx(Vector2.UP), "왼쪽에서 오른쪽으로 그으면 위를 본다")


func test_reverse_move_keeps_facing() -> void:
	var b := _battle()
	var u := _units(b, ["p0"])[0]
	u.facing = Vector2.UP
	var start := u.center
	Orders.move_reverse(u, start + Vector2(0, 3))
	for i in 10:
		b.step()
	check(u.center.y > start.y, "뒤로 물러난다")
	check(u.facing.is_equal_approx(Vector2.UP), "정면은 그대로")


func test_attack_order_closes_to_max_range_and_stops() -> void:
	var b := _battle()
	var u := b.add_unit(BattleUnit.new("x", "player", types["infantry_platoon"], Vector2(30, 26)))
	var foe := b.unit_by_id("e")
	u.stance = BattleUnit.Stance.HOLD
	b.step()
	Orders.attack(u, foe)
	var start := b.distance_between(u, foe)
	# 가장 가까이 간 거리를 본다. 그 뒤 총격전에 져서 물러날 수도 있다.
	var d := start
	for i in 400:
		b.step()
		d = minf(d, b.distance_between(u, foe))
	var reach := 300.0 / BattleMap.TILE_METERS
	check(start > reach and d <= reach and d > reach * 0.7, "최대 사거리 근처에서 멈춘다: %.1f → %.1f (사거리 %.1f)" % [start, d, reach])
	check(u.focus_target == "e", "그 적을 먼저 쏜다")
	Orders.move(u, Vector2(10, 33))
	check(not u.attack_move, "이동 명령을 내리면 공격 명령은 끝난다")


func test_reserves_take_the_line_stance() -> void:
	var b := StageLoader.load_file("res://data/stages/practice.json")
	var line := b.front_line("player_main")
	var tank := b.unit_by_id("p_tank1")
	Orders.set_stance(b, [tank] as Array[BattleUnit], BattleUnit.Stance.RETREAT)
	Orders.add_reserves(b, line, [tank] as Array[BattleUnit])
	check(tank.stance == line.stance, "예비대가 되면 전선 태세를 따른다")
	var members: Array[BattleUnit] = []
	for id in line.units:
		members.append(b.unit_by_id(id))
	Orders.set_stance(b, members, BattleUnit.Stance.HOLD)
	check(line.stance == BattleUnit.Stance.HOLD and tank.stance == BattleUnit.Stance.HOLD, "전선 태세를 바꾸면 예비대도 바뀐다")


func test_draw_empty_line_then_assign_and_remove() -> void:
	var b := _battle()
	var line := Orders.create_front_line(b, "player", PackedVector2Array([Vector2(50, 28), Vector2(5, 28)]))
	check(line != null and b.front_lines.has(line) and line.units.is_empty(), "부대 없이 전선만 긋는다")
	Orders.assign_to_line(b, line, _units(b, ["p2"]))
	check(line.units == ["p2"], "하나 넣기")
	check(line.slot_target("p2") is Vector2 and b.unit_by_id("p2").move_target == line.slot_target("p2"), "넣자마자 자리가 정해진다")
	check_near((line.slot_target("p2") as Vector2).x, 27.5, "혼자면 가운데")
	Orders.assign_to_line(b, line, _units(b, ["p0"]))
	check(line.units == ["p2", "p0"], "선 위 가까운 순서로 다시 줄 선다: %s" % [line.units])
	check((line.slot_target("p0") as Vector2).x < 20.0 and (line.slot_target("p2") as Vector2).x > 35.0, "넣을 때마다 자리를 다시 나눈다")
	Orders.leave_line(b, _units(b, ["p0", "p2"]))
	check(line.units.is_empty() and b.front_lines.has(line), "모두 빼도 그어 놓은 전선은 남는다")
	Orders.delete_line(b, line)
	check(not b.front_lines.has(line), "전선 지우기")


func test_assign_moves_unit_from_other_line() -> void:
	var b := _battle()
	var first := Orders.create_front_line(b, "player", PackedVector2Array([Vector2(5, 28), Vector2(50, 28)]))
	var second := Orders.create_front_line(b, "player", PackedVector2Array([Vector2(5, 20), Vector2(50, 20)]))
	Orders.assign_to_line(b, first, _units(b, ["p0", "p1"]))
	Orders.assign_to_line(b, second, _units(b, ["p1"]))
	check(first.units == ["p0"] and second.units == ["p1"], "다른 전선에서 옮겨 온다")
	check_near((first.slot_target("p0") as Vector2).x, 27.5, "남은 전선은 다시 나눠 선다")
	Orders.set_line_stance(b, second, BattleUnit.Stance.ATTACK)
	check(b.unit_by_id("p1").stance == BattleUnit.Stance.ATTACK, "전선 태세는 부대에도")
