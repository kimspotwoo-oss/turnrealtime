extends SceneTree
## 난이도 재기: "초보 계획"(공세선을 마을까지 긋고 전차를 같이 보냄)을 시드 10개로 돌린다.
## godot --headless -s tools/novice_bench.gd -- [easy|normal|hard ...]

const SEEDS := [1943, 1, 2, 3, 4, 5, 6, 7, 8, 9]


func _init() -> void:
	var diffs: Array = OS.get_cmdline_user_args()
	if diffs.is_empty():
		diffs = ["easy", "normal", "hard"]
	var types := UnitType.load_all()
	for diff in diffs:
		var wins := 0
		var lines: Array[String] = []
		var guns_by := {}
		for s in SEEDS:
			var b := StageLoader.load_file("res://data/stages/practice.json", types, s, diff)
			Orders.set_offensive(b, b.front_line("player_main"), PackedVector2Array([Vector2(14, 9), Vector2(46, 9)]))
			Orders.move(b.unit_by_id("p_tank1"), Vector2(20, 12))
			Orders.move(b.unit_by_id("p_tank2"), Vector2(40, 12))
			while b.winner == "":
				b.run_turn()
				for u in b.units:
					for k in u.turn_log.get("guns_by", {}):
						var key: String = u.side + "←" + k
						guns_by[key] = guns_by.get(key, 0) + u.turn_log["guns_by"][k]
			if b.winner == "player":
				wins += 1
			lines.append("%d:%s@%d" % [s, "W" if b.winner == "player" else "L", b.turn])
		print("%s: %d/10  %s" % [diff, wins, " ".join(lines)])
		print("  잃은 포 (진영←쏜 병과): ", guns_by)
	quit()
