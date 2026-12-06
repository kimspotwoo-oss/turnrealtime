class_name FrontLine
extends RefCounted
## 전선: 여러 부대를 하나의 선으로 묶어 한 번에 명령한다 (기획서 '전선 기능').
##
## 1단계에는 통신 지연이 없으므로 전선 명령은 준비기간에 apply() 로 한 번 내리고,
## 실행기간에는 update() 가 보조만 한다: 공세선에서 앞서 나간 부대를 기다리게 하고,
## 무너진 자리를 예비대로 메운다.

var id: String
var side: String
## 전선 (칸 좌표 꺾은선).
var points: PackedVector2Array
## 적이 있는 쪽. 각 구간에서 이쪽을 향한 법선이 부대의 정면이 된다.
var enemy_dir: Vector2
## 전선에 선 부대 id. 순서대로 선을 따라 고르게 나눠 선다.
var units: Array[String] = []
## 전선 뒤에 대기하는 부대 id. 전선에 구멍이 나면 메운다.
var reserves: Array[String] = []
var stance := BattleUnit.Stance.HOLD
## 공세선: 비어 있지 않으면 전선 전체가 나란히 이 선까지 전진한다.
var offensive: PackedVector2Array
## 후퇴선: 후퇴 태세나 패주 때 물러날 선.
var retreat: PackedVector2Array
## 플레이어가 "전선 긋기"로 먼저 그은 전선. 부대를 모두 빼도 지우지 않는다.
var keep_when_empty := false

## 공세선에서 이만큼(진행 비율) 앞서면 나머지를 기다린다.
const PACE_SLACK := 0.08
## 맡은 예비대가 무너졌을 때 다른 구간의 예비대를 불러오는 한계 (곧장 가서 걸리는 분).
## 턴 길이와 상관없이 실제 시간으로 잰다.
const RESERVE_REACH_MINUTES := 5.0

## 부대 id → {"slot": float, "start": Vector2, "target": Vector2}
var _slots := {}
## 전진할 때 예비대가 따라갈 자리 (부대 id → 칸). 공세선을 정할 때 한 번 계산한다.
var reserve_targets := {}


func _init(p_id: String, p_side: String, p_points: PackedVector2Array, p_enemy_dir: Vector2) -> void:
	id = p_id
	side = p_side
	points = p_points
	enemy_dir = p_enemy_dir.normalized()


## 준비기간의 전선 명령. 개별 명령을 받은 부대는 건드리지 않는다.
func apply(battle: Battle) -> void:
	_slots.clear()
	var n := units.size()
	if n == 0:
		return
	var width := polyline_length(points) / n
	for i in n:
		var u := battle.unit_by_id(units[i])
		if u == null:
			continue
		var f := (i + 0.5) / n
		var pos := point_at(points, f)
		var target := pos if offensive.is_empty() else point_at(offensive, f)
		_slots[u.id] = {"slot": f, "start": u.center, "target": target}
		if u.individual:
			continue
		u.facing = facing_at(points if offensive.is_empty() else offensive, f)
		u.arrive_facing = u.facing
		u.set_formation("line", roundi(width))
		u.stance = stance
		u.move_target = target
		u.waypoints.clear()
		if not retreat.is_empty():
			u.retreat_point = point_at(retreat, f)
	for rid in reserves:
		var r := battle.unit_by_id(rid)
		if r != null and r.is_alive() and not r.individual and reserve_targets.has(rid):
			r.move_target = reserve_targets[rid]
			r.waypoints.clear()


## 공세선을 정한다 (빈 선이면 전진 취소). 예비대는 전선과의 거리를 유지하며 따라간다.
func set_offensive(battle: Battle, line: PackedVector2Array) -> void:
	for rid in reserve_targets:
		var r := battle.unit_by_id(rid)
		if r != null and reserves.has(rid) and not r.individual:
			r.move_target = null
	reserve_targets.clear()
	offensive = line
	if not offensive.is_empty():
		var shift := point_at(offensive, 0.5) - point_at(points, 0.5)
		for rid in reserves:
			var r := battle.unit_by_id(rid)
			if r != null and r.is_alive():
				var to := r.center + shift
				reserve_targets[rid] = Vector2(clampf(to.x, 0, battle.map.width - 1), clampf(to.y, 0, battle.map.height - 1))
	apply(battle)


## 지금 전선(또는 가고 있는 공세선)을 적 쪽으로 tiles 칸 옮긴 선. 음수면 뒤로.
func shifted(battle: Battle, tiles: float) -> PackedVector2Array:
	var base := points if offensive.is_empty() else offensive
	var out := PackedVector2Array()
	for p in base:
		var q := p + enemy_dir * tiles
		out.append(Vector2(clampf(q.x, 0, battle.map.width - 1), clampf(q.y, 0, battle.map.height - 1)))
	return out


## 실행기간 매 틱: 공세선 보조와 예비대 투입.
func update(battle: Battle) -> void:
	_fill_gaps(battle)
	_keep_pace(battle)


func slot_of(unit_id: String) -> float:
	return _slots.get(unit_id, {}).get("slot", -1.0)


## 부대가 전선에서 설 자리 (공세선이 있으면 공세선 위). 전선 부대가 아니면 null.
## 부대를 넣자마자 화면에 어디로 들어갈지 보여 줄 때 쓴다.
func slot_target(unit_id: String):
	var slot: Dictionary = _slots.get(unit_id, {})
	return slot.get("target", null)


## 무너진(패닉·패주·전멸) 부대 자리에 그 구간을 맡은 예비대를 보낸다 (reserve_for_gap).
## 무너진 부대는 예비대로 돌아가서, 회복하면 다시 구멍을 메울 수 있다.
func _fill_gaps(battle: Battle) -> void:
	for i in units.size():
		var u := battle.unit_by_id(units[i])
		if u != null and u.is_alive() and u.state() < Morale.State.PANIC:
			continue
		var slot: Dictionary = _slots.get(units[i], {})
		if slot.is_empty():
			continue
		var r := reserve_for_gap(battle, slot["slot"], slot["target"])
		if r == null:
			continue
		reserves.erase(r.id)
		_slots.erase(units[i])
		if u != null and u.is_alive():
			u.move_target = null
			u.waypoints.clear()
			reserves.append(u.id)
		units[i] = r.id
		send_to_slot(r, slot["slot"], slot["target"])


## 예비대는 전선을 나눠 맡는다. 살아 있는 예비대를 전선에 비춘 자리 순서로 늘어놓고, 전선을
## 그 수만큼 똑같이 나눠 하나씩 맡긴다. 구멍(전선 비율 f)이 난 구간을 맡은 예비대가 싸울 수
## 있고 RESERVE_REACH_MINUTES 안에 닿으면 그 부대가 간다. 아니면 그 안에 닿는 예비대 가운데
## 가장 빨리 닿는 부대가 간다. 그것도 없으면 null: 전선 반대쪽 끝에서 몇 분씩 걸어오느라
## 제 구간을 비우지 않는다.
func reserve_for_gap(battle: Battle, f: float, target: Vector2) -> BattleUnit:
	var owner := sector_owner(battle, f)
	if owner != null and _usable_reserve(owner) and travel_minutes(owner, target) <= RESERVE_REACH_MINUTES:
		return owner
	var best: BattleUnit = null
	var best_minutes := RESERVE_REACH_MINUTES
	for rid in reserves:
		var r := battle.unit_by_id(rid)
		if r == null or not _usable_reserve(r):
			continue
		var minutes := travel_minutes(r, target)
		if minutes <= best_minutes:
			best_minutes = minutes
			best = r
	return best


## 무너진 채 비어 있는 자리 수: 메울 예비대가 없거나 너무 멀다 (화면 표시용).
func open_gaps(battle: Battle) -> int:
	var n := 0
	for uid in units:
		var u := battle.unit_by_id(uid)
		if u != null and u.is_alive() and u.state() < Morale.State.PANIC:
			continue
		var slot: Dictionary = _slots.get(uid, {})
		if not slot.is_empty() and reserve_for_gap(battle, slot["slot"], slot["target"]) == null:
			n += 1
	return n


## 전선 비율 f 구간을 맡은 예비대 (무너진 상태여도 돌려준다). 예비대가 없으면 null.
func sector_owner(battle: Battle, f: float) -> BattleUnit:
	var order := sector_order(battle)
	if order.is_empty():
		return null
	return order[clampi(floori(f * order.size()), 0, order.size() - 1)]


## 살아 있는 예비대를 전선에 비춘 자리 순서로 늘어놓은 것. i 번째가 [i/n, (i+1)/n] 구간을 맡는다.
func sector_order(battle: Battle) -> Array[BattleUnit]:
	var order: Array[BattleUnit] = []
	var proj := {}
	for rid in reserves:
		var r := battle.unit_by_id(rid)
		if r != null and r.is_alive():
			order.append(r)
			proj[r.id] = project(points, r.center)
	order.sort_custom(func(a, b): return proj[a.id] < proj[b.id] or (proj[a.id] == proj[b.id] and a.id < b.id))
	return order


## 예비대가 맡은 구간 [시작, 끝] (전선 비율). 예비대가 아니면 빈 배열.
func reserve_sector(battle: Battle, unit_id: String) -> PackedFloat32Array:
	var order := sector_order(battle)
	for i in order.size():
		if order[i].id == unit_id:
			return PackedFloat32Array([float(i) / order.size(), float(i + 1) / order.size()])
	return PackedFloat32Array()


## 곧장 갈 때 걸리는 분 (지형은 빼고 어림한다).
static func travel_minutes(r: BattleUnit, p: Vector2) -> float:
	var per_min := float(r.type.speed.get("vehicle", r.type.speed.get("foot", 1.0)))
	return r.center.distance_to(p) / per_min


static func _usable_reserve(r: BattleUnit) -> bool:
	return r.is_alive() and r.state() < Morale.State.PANIC


func nearest_reserve(battle: Battle, p: Vector2, prefer_vehicle := false) -> BattleUnit:
	var best: BattleUnit = null
	var best_score := INF
	for rid in reserves:
		var r := battle.unit_by_id(rid)
		if r == null or not _usable_reserve(r):
			continue
		var score := r.center.distance_to(p)
		if prefer_vehicle and r.type.is_vehicle():
			score -= 1000.0
		if score < best_score:
			best_score = score
			best = r
	return best


## 예비대 하나를 전선의 한 자리로 보낸다.
func send_to_slot(r: BattleUnit, f: float, target: Vector2) -> void:
	_slots[r.id] = {"slot": f, "start": r.center, "target": target}
	r.individual = false
	r.facing = facing_at(points, f)
	r.arrive_facing = r.facing
	r.stance = stance
	r.move_target = target
	r.waypoints.clear()
	if not retreat.is_empty():
		r.retreat_point = point_at(retreat, f)


## 공세선: 앞서 나간 부대는 뒤처진 부대를 기다려 나란히 전진한다.
## 적과 교전 중인 부대는 기다리지 않고, 고착되거나 무너진 부대는 기다려 주지 않는다.
## pace_hold 는 Battle.step 이 틱마다 지우므로 여기서는 세우기만 한다.
func _keep_pace(battle: Battle) -> void:
	if offensive.is_empty():
		return
	var progress := {}
	var slowest := INF
	for uid in units:
		var u := battle.unit_by_id(uid)
		if u == null or not u.is_alive() or u.individual or not _slots.has(uid):
			continue
		var s: Dictionary = _slots[uid]
		var total: float = (s["start"] as Vector2).distance_to(s["target"])
		var p := 1.0 if total < 0.01 else 1.0 - u.center.distance_to(s["target"]) / total
		progress[uid] = p
		if u.state() < Morale.State.PANIC and not u.is_pinned():
			slowest = minf(slowest, p)
	if slowest == INF:
		# 기다려 줄 부대가 없다. 공세선은 그대로 둔다.
		return
	for uid in progress:
		var u := battle.unit_by_id(uid)
		u.pace_hold = u.reaction.is_empty() and progress[uid] > slowest + PACE_SLACK
	if slowest >= 0.99:
		# 모두 도착하면 공세선이 새 전선이 된다.
		points = offensive
		offensive = PackedVector2Array()
		reserve_targets.clear()
		for uid in progress:
			battle.unit_by_id(uid).pace_hold = false


# --- 꺾은선 도우미 -----------------------------------------------------------

static func polyline_length(line: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, line.size()):
		total += line[i - 1].distance_to(line[i])
	return total


## 꺾은선에서 길이 비율 f(0~1) 지점.
static func point_at(line: PackedVector2Array, f: float) -> Vector2:
	if line.size() == 1:
		return line[0]
	var want := polyline_length(line) * clampf(f, 0.0, 1.0)
	for i in range(1, line.size()):
		var seg := line[i - 1].distance_to(line[i])
		if want <= seg or i == line.size() - 1:
			return line[i - 1].lerp(line[i], 0.0 if seg == 0.0 else minf(1.0, want / seg))
		want -= seg
	return line[line.size() - 1]


## 점 p 를 꺾은선에 비췄을 때 가장 가까운 지점의 길이 비율 (0~1).
static func project(line: PackedVector2Array, p: Vector2) -> float:
	var total := polyline_length(line)
	if line.size() < 2 or total == 0.0:
		return 0.5
	var best_d := INF
	var best_f := 0.0
	var walked := 0.0
	for i in range(1, line.size()):
		var a := line[i - 1]
		var b := line[i]
		var q := Geometry2D.get_closest_point_to_segment(p, a, b)
		var d := q.distance_to(p)
		if d < best_d:
			best_d = d
			best_f = (walked + a.distance_to(q)) / total
		walked += a.distance_to(b)
	return best_f


## 길이 비율 f 지점 구간의 법선 중 적 쪽을 향한 것.
func facing_at(line: PackedVector2Array, f: float) -> Vector2:
	if line.size() < 2:
		return enemy_dir
	var a := point_at(line, maxf(0.0, f - 0.01))
	var b := point_at(line, minf(1.0, f + 0.01))
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	return n if n.dot(enemy_dir) >= 0.0 else -n
