class_name BattleView3D
extends SubViewportContainer
## 집중전투를 비스듬히 내려다보는 3D 판으로 보여 주는 화면 (시제품).
##
## 전투 계산(sim/)은 2D 그대로 두고, 여기서는 그 결과를 3D로 그리기만 한다.
## 칸 좌표 (x, y)는 3D에서 (x, 0, y)이고, 한 칸(25m)이 길이 1이다.
## 부대는 위에서 본 그림(assets/units)을 받침 위에 눕힌 "말"로 보여 준다.
##
## 마우스
##   왼쪽 클릭 = 선택 (Shift = 추가), 왼쪽 끌기 = 화면 이동,
##   오른쪽 클릭 = 이동·공격 (Shift = 경유점, Ctrl = 후진), 오른쪽(또는 가운데) 끌기 = 돌리기·기울이기,
##   휠 = 확대·축소.
## 터치
##   누르기 = 선택, 한 손가락 끌기 = 화면 이동, 두 손가락 = 확대·축소와 돌리기.

## 진영 → 그림 국적. 연습 스테이지는 공격측이 독일, 방어측이 소련이다.
const SIDE_ART := {"player": "ger", "ai": "sov"}
## 병과 기호 → 그림 이름.
const ICON_ART := {"infantry": "infantry", "armor": "tank-medium", "anti_tank": "at-gun", "mortar": "mortar"}
## 말 하나의 크기 (칸). 실제보다 크게 그려야 판 위에서 알아볼 수 있다.
const PIECE_SIZE := {"infantry": 0.95, "tank-medium": 1.15, "at-gun": 1.0, "mortar": 0.9}
## 보병 말 하나가 나타내는 사람 수.
const MEN_PER_PIECE := 5
const SIDE_COLORS := {"player": Color(0.2, 0.4, 0.9), "ai": Color(0.85, 0.25, 0.2)}
const TERRAIN_COLORS := {
	"open": Color(0.58, 0.62, 0.4),
	"road": Color(0.5, 0.45, 0.36),
	"forest": Color(0.28, 0.36, 0.2),
	"village": Color(0.55, 0.5, 0.42),
	"hedge": Color(0.5, 0.56, 0.36),
	"wall": Color(0.55, 0.56, 0.4),
	"trench": Color(0.36, 0.29, 0.2),
}
## 지형 그림에서 한 칸의 픽셀 수.
const TEX_PER_TILE := 8
## 사격선을 보여 주는 시간 (틱). 2D 화면과 같다.
const FIRE_LINE_TICKS := 4
## 남은 탄흔 수의 상한.
const MAX_CRATERS := 300

var screen  # battle_screen.gd (순환 참조를 피하려고 타입을 적지 않는다)
var battle: Battle

var _viewport: SubViewport
var _root: Node3D
var _camera: Camera3D
var _board: Node3D
var _pieces_root: Node3D
var _fx_root: Node3D
var _lines: MeshInstance3D
var _lines_mesh: ImmediateMesh
var _font: Font

## 카메라: 판 위 한 점을 보고 그 둘레를 돈다.
var cam_target := Vector3.ZERO
var cam_yaw := 0.0
var cam_pitch := deg_to_rad(55.0)
var cam_dist := 45.0

## 부대 id → {"key": String, "nodes": Array[Node3D], "label": Label3D, "pos": Array[Vector3], "yaw": float}
var _units := {}
## 날아가는 포탄: 키 → {"node", "from", "to", "start", "land", "apex", "indirect"}
var _shells := {}
## 폭발·연기 따위: {"node", "age", "life", "kind", "grow"}
var _effects: Array[Dictionary] = []
var _craters: Array[Node3D] = []
var _textures := {}
var _materials := {}

var _press_pos = null
var _press_button := 0
var _dragged := false
var _touches := {}


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# 오른쪽 명령 칸(300px)에 가리지 않게 그 앞까지만 그린다.
	offset_right = -300
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.handle_input_locally = false
	add_child(_viewport)
	_root = Node3D.new()
	_viewport.add_child(_root)
	_camera = Camera3D.new()
	_camera.fov = 40.0
	_camera.far = 400.0
	_root.add_child(_camera)
	_font = load("res://assets/fonts/Pretendard-Bold.woff2")

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.16, 0.18, 0.2)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.78, 0.85)
	e.ambient_light_energy = 0.35
	env.environment = e
	_root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(-35.0), 0.0)
	sun.light_energy = 0.75
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	_root.add_child(sun)

	_pieces_root = Node3D.new()
	_root.add_child(_pieces_root)
	_fx_root = Node3D.new()
	_root.add_child(_fx_root)
	_lines_mesh = ImmediateMesh.new()
	_lines = MeshInstance3D.new()
	_lines.mesh = _lines_mesh
	_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.vertex_color_use_as_albedo = true
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_lines.material_override = lm
	_root.add_child(_lines)


## 새 전투를 판에 올린다 (처음부터 다시 열 때마다).
func set_battle(b: Battle) -> void:
	battle = b
	for n in _pieces_root.get_children():
		n.queue_free()
	for n in _fx_root.get_children():
		n.queue_free()
	_units.clear()
	_shells.clear()
	_effects.clear()
	_craters.clear()
	if _board != null:
		_board.queue_free()
	_board = _build_board(b.map)
	_root.add_child(_board)
	cam_target = Vector3(b.map.width / 2.0, 0.0, b.map.height / 2.0 + 4.0)
	cam_yaw = 0.0
	cam_pitch = deg_to_rad(55.0)
	cam_dist = maxf(b.map.width, b.map.height) * 1.05
	_update_camera()


# --- 판 -------------------------------------------------------------------

func _build_board(map: BattleMap) -> Node3D:
	var board := Node3D.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7

	# 땅: 칸마다 색을 조금씩 흔들어 얼룩지게 한다.
	var img := Image.create(map.width * TEX_PER_TILE, map.height * TEX_PER_TILE, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.frequency = 0.04
	for py in img.get_height():
		for px in img.get_width():
			var t := Vector2i(px / TEX_PER_TILE, py / TEX_PER_TILE)
			var c: Color = TERRAIN_COLORS[map.terrain_at(t)]
			var n := noise.get_noise_2d(px, py) * 0.07 + rng.randf_range(-0.015, 0.015)
			img.set_pixel(px, py, Color(c.r + n, c.g + n, c.b + n * 0.7))
	img.generate_mipmaps()
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_texture = ImageTexture.create_from_image(img)
	ground_mat.roughness = 1.0
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(map.width, map.height)
	ground.mesh = plane
	ground.material_override = ground_mat
	ground.position = Vector3(map.width / 2.0 - 0.5, 0.0, map.height / 2.0 - 0.5)
	board.add_child(ground)

	# 판 받침: 탁자 위에 놓인 보드게임 판처럼 두께를 준다.
	var edge := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(map.width + 1.2, 0.8, map.height + 1.2)
	edge.mesh = box
	edge.material_override = _color_mat(Color(0.24, 0.17, 0.11))
	edge.position = ground.position - Vector3(0, 0.41, 0)
	board.add_child(edge)

	# 숲: 칸마다 나무 세 그루. 마을: 칸마다 집 한 채.
	var trees: Array[Transform3D] = []
	var houses: Array[Transform3D] = []
	var bushes: Array[Transform3D] = []
	var walls: Array[Transform3D] = []
	var berms: Array[Transform3D] = []
	for y in map.height:
		for x in map.width:
			var here := map.terrain_at(Vector2i(x, y))
			# 엄폐물은 줄로 놓인다: 옆 칸이 같으면 동서로, 아니면 남북으로 눕힌다.
			var along := Basis.IDENTITY
			if map.terrain_at(Vector2i(x - 1, y)) != here and map.terrain_at(Vector2i(x + 1, y)) != here:
				along = Basis(Vector3.UP, PI / 2.0)
			match here:
				"hedge":
					for i in 3:
						var s := rng.randf_range(0.8, 1.2)
						var p := Vector3(x, 0.0, y) + along * Vector3(-0.33 + i * 0.33 + rng.randf_range(-0.06, 0.06), 0.0, rng.randf_range(-0.06, 0.06))
						bushes.append(Transform3D(Basis.from_scale(Vector3(s, s * rng.randf_range(0.8, 1.1), s)), p))
				"wall":
					walls.append(Transform3D(along.rotated(Vector3.UP, rng.randf_range(-0.04, 0.04)), Vector3(x, 0.0, y)))
				"trench":
					# 파낸 흙을 앞뒤로 쌓은 둔덕 두 줄.
					var ridge := along * Basis(Vector3.UP, PI / 2.0)
					berms.append(Transform3D(ridge, Vector3(x, 0.0, y) + along * Vector3(0, 0, -0.32)))
					berms.append(Transform3D(ridge, Vector3(x, 0.0, y) + along * Vector3(0, 0, 0.32)))
				"forest":
					for i in 3:
						var s := rng.randf_range(0.8, 1.25)
						var p := Vector3(x + rng.randf_range(-0.4, 0.4), 0.0, y + rng.randf_range(-0.4, 0.4))
						trees.append(Transform3D(Basis.from_scale(Vector3(s, s, s)), p))
				"village":
					if rng.randf() < 0.8:
						var b := Basis(Vector3.UP, deg_to_rad(rng.randi_range(0, 3) * 90.0 + rng.randf_range(-8, 8)))
						var p := Vector3(x + rng.randf_range(-0.15, 0.15), 0.0, y + rng.randf_range(-0.15, 0.15))
						houses.append(Transform3D(b, p))
	var crown := CylinderMesh.new()
	crown.top_radius = 0.0
	crown.bottom_radius = 0.32
	crown.height = 0.9
	crown.radial_segments = 7
	board.add_child(_multi(crown, trees, Vector3(0, 0.6, 0), Color(0.16, 0.3, 0.14)))
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.04
	trunk.bottom_radius = 0.05
	trunk.height = 0.2
	trunk.radial_segments = 5
	board.add_child(_multi(trunk, trees, Vector3(0, 0.1, 0), Color(0.3, 0.22, 0.14)))
	var bush := SphereMesh.new()
	bush.radius = 0.2
	bush.height = 0.32
	bush.radial_segments = 8
	bush.rings = 4
	board.add_child(_multi(bush, bushes, Vector3(0, 0.14, 0), Color(0.2, 0.33, 0.15)))
	var stone := BoxMesh.new()
	stone.size = Vector3(1.0, 0.18, 0.16)
	board.add_child(_multi(stone, walls, Vector3(0, 0.09, 0), Color(0.6, 0.58, 0.54)))
	var berm := PrismMesh.new()
	berm.size = Vector3(0.28, 0.1, 1.0)
	board.add_child(_multi(berm, berms, Vector3(0, 0.05, 0), Color(0.42, 0.35, 0.25)))
	var wall := BoxMesh.new()
	wall.size = Vector3(0.55, 0.3, 0.4)
	board.add_child(_multi(wall, houses, Vector3(0, 0.15, 0), Color(0.82, 0.78, 0.68)))
	var roof := PrismMesh.new()
	roof.size = Vector3(0.62, 0.22, 0.46)
	board.add_child(_multi(roof, houses, Vector3(0, 0.41, 0), Color(0.5, 0.26, 0.18)))

	# 점령 목표: 땅 위의 흰 테두리와 이름.
	var capture: Dictionary = battle.victory.get("capture", {})
	for side in capture:
		for rect in capture[side]:
			var r := Rect2(Vector2(rect.position), Vector2(rect.size))
			var x0 := r.position.x - 0.5
			var z0 := r.position.y - 0.5
			for e in [[x0 + r.size.x / 2.0, z0, r.size.x, 0.12], [x0 + r.size.x / 2.0, z0 + r.size.y, r.size.x, 0.12],
					[x0, z0 + r.size.y / 2.0, 0.12, r.size.y], [x0 + r.size.x, z0 + r.size.y / 2.0, 0.12, r.size.y]]:
				var bar := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(e[2], 0.03, e[3])
				bar.mesh = bm
				bar.material_override = _color_mat(Color(1, 1, 1, 0.9), true)
				bar.position = Vector3(e[0], 0.02, e[1])
				board.add_child(bar)
			var label := _label("점령 목표", 30)
			label.position = Vector3(r.position.x - 0.5 + r.size.x / 2.0, 0.6, r.position.y - 0.5)
			board.add_child(label)
	return board


func _multi(mesh: Mesh, xforms: Array[Transform3D], offset: Vector3, color: Color) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		var t := xforms[i]
		mm.set_instance_transform(i, Transform3D(t.basis, t.origin + t.basis * offset))
	var inst := MultiMeshInstance3D.new()
	inst.multimesh = mm
	inst.material_override = _color_mat(color)
	return inst


func _color_mat(c: Color, unshaded := false, alpha := false) -> StandardMaterial3D:
	var key := "%s %s %s" % [c, unshaded, alpha]
	if _materials.has(key) and not alpha:
		return _materials[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if alpha:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_materials[key] = m
	return m


func _label(text: String, size := 48) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = _font
	l.font_size = size
	l.pixel_size = 0.0006
	l.fixed_size = true
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.outline_size = 12
	l.outline_modulate = Color(0, 0, 0, 0.85)
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return l


# --- 매 프레임 ---------------------------------------------------------------

func _process(delta: float) -> void:
	if battle == null or not is_visible_in_tree():
		return
	var now: float = float(battle.tick) + (screen._tick_accum if screen.running else 0.0)
	_sync_units(delta)
	_sync_shells(now)
	_update_effects(delta)
	_draw_lines(now)


## 말: 부대마다 남은 구성원만큼 말을 놓고, 진형 자리로 부드럽게 옮긴다.
func _sync_units(delta: float) -> void:
	var seen := {}
	for u in battle.units:
		if not u.is_alive() or not screen.is_shown(u):
			continue
		seen[u.id] = true
		var spec := _pieces_for(u)
		var entry: Dictionary = _units.get(u.id, {})
		if entry.is_empty() or entry["key"] != spec["key"]:
			var old_pos: Array = []
			if not entry.is_empty():
				old_pos = entry["pos"]
				_drop_wrecks(u, entry, spec)
				_free_entry(entry)
			entry = _make_entry(u, spec)
			if not old_pos.is_empty():
				for i in mini(old_pos.size(), entry["pos"].size()):
					entry["pos"][i] = old_pos[i]
			_units[u.id] = entry
		_place_entry(u, entry, delta)
	for id in _units.keys():
		if not seen.has(id):
			var u: BattleUnit = battle.unit_by_id(id)
			if u != null and not u.is_alive():
				_drop_wrecks(u, _units[id], {"count": 0})
			_free_entry(_units[id])
			_units.erase(id)


## 부대를 어떤 그림의 말 몇 개로 보여 줄지.
func _pieces_for(u: BattleUnit) -> Dictionary:
	var art: String = ICON_ART.get(u.type.symbol_icon, "infantry")
	var count := 1
	match art:
		"tank-medium":
			count = u.alive_count("vehicle")
		"infantry":
			count = ceili(float(u.alive_count("man")) / MEN_PER_PIECE)
		_:
			count = u.alive_count("gun")
			if count == 0:
				# 포를 잃고 사람만 남았다.
				art = "infantry"
				count = maxi(1, ceili(float(u.alive_count("man")) / MEN_PER_PIECE))
	var sel: bool = screen.selected.has(u)
	return {"art": art, "count": maxi(count, 1), "key": "%s %d %s %s" % [art, count, sel, u.state()]}


func _make_entry(u: BattleUnit, spec: Dictionary) -> Dictionary:
	var nodes: Array[Node3D] = []
	var pos: Array = []
	var tex := _texture(spec["art"], SIDE_ART.get(u.side, "ger"))
	var size: float = PIECE_SIZE[spec["art"]]
	var side_color: Color = SIDE_COLORS.get(u.side, Color.WHITE)
	var base_color := Color.WHITE if screen.selected.has(u) else side_color.darkened(0.15)
	if u.state() >= Morale.State.PANIC:
		base_color = base_color.lightened(0.5)
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = size * 0.5
	base_mesh.bottom_radius = size * 0.52
	base_mesh.height = 0.08
	base_mesh.radial_segments = 20
	for i in spec["count"]:
		var piece := Node3D.new()
		var base := MeshInstance3D.new()
		base.mesh = base_mesh
		base.material_override = _color_mat(base_color)
		base.position.y = 0.04
		piece.add_child(base)
		var spr := Sprite3D.new()
		spr.texture = tex
		spr.pixel_size = size / maxf(tex.get_width(), tex.get_height())
		spr.rotation.x = -PI / 2.0
		spr.position.y = 0.09
		spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		spr.shaded = true
		spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		piece.add_child(spr)
		_pieces_root.add_child(piece)
		nodes.append(piece)
		pos.append(Vector3(u.center.x, 0.0, u.center.y))
	var label := _label("", 26)
	_pieces_root.add_child(label)
	return {"key": spec["key"], "nodes": nodes, "label": label, "pos": pos, "yaw": _yaw_of(u.facing), "art": spec["art"]}


func _free_entry(entry: Dictionary) -> void:
	for n in entry["nodes"]:
		n.queue_free()
	entry["label"].queue_free()


func _place_entry(u: BattleUnit, entry: Dictionary, delta: float) -> void:
	var nodes: Array = entry["nodes"]
	var slots := _slots(u, nodes.size())
	var k := 1.0 - exp(-delta * 8.0)
	var want_yaw := _yaw_of(u.facing)
	entry["yaw"] = lerp_angle(entry["yaw"], want_yaw, k)
	for i in nodes.size():
		var p: Vector3 = entry["pos"][i]
		p = p.lerp(slots[i], k)
		entry["pos"][i] = p
		nodes[i].position = p
		nodes[i].rotation.y = entry["yaw"]
	var label: Label3D = entry["label"]
	label.position = Vector3(u.center.x, 1.3, u.center.y)
	var text := ""
	if screen.strength_known(u):
		text = "%s %d" % [u.type.name, u.alive_count(screen.strength_kind(u))]
	else:
		text = "?"
	if u.side == screen.PLAYER_SIDE and u.hold_reason == "pinned":
		text += " · 고착"
	elif u.state() != Morale.State.STEADY:
		text += " · " + screen.STATE_NAMES[u.state()]
	label.text = text
	label.modulate = Color.WHITE if u.side == screen.PLAYER_SIDE else Color(1.0, 0.75, 0.7)


## 말을 놓을 자리: 부대가 차지한 진형 자리를 고르게 나눈다.
func _slots(u: BattleUnit, n: int) -> Array[Vector3]:
	var fwd := u.facing.normalized()
	var right := Vector2(-fwd.y, fwd.x)
	var spots: Array[Vector2] = []
	for o in u.offsets:
		spots.append(u.center + right * o.x + fwd * o.y)
	if spots.is_empty():
		spots.append(u.center)
	var out: Array[Vector3] = []
	for i in n:
		var p: Vector2
		if n <= spots.size():
			# 자리가 남으면 양 끝까지 고르게 벌린다.
			var f := 0.5 if n == 1 else float(i) / (n - 1)
			p = spots[roundi(f * (spots.size() - 1))]
		else:
			p = spots[i % spots.size()] + right * 0.3 * (i / spots.size())
		out.append(Vector3(p.x, 0.0, p.y))
	return out


static func _yaw_of(facing: Vector2) -> float:
	# 그림의 위쪽(앞)이 -Z(지도 위쪽)를 보게 놓은 뒤, 부대 정면 쪽으로 돌린다.
	return atan2(-facing.x, -facing.y)


## 전차·포가 줄면 사라진 자리에 검게 탄 잔해와 연기를 남긴다.
func _drop_wrecks(u: BattleUnit, entry: Dictionary, spec: Dictionary) -> void:
	if entry.get("art", "") == "infantry":
		return
	var lost: int = entry["nodes"].size() - (spec["count"] if spec.get("art", entry["art"]) == entry["art"] else 0)
	for i in range(entry["nodes"].size() - 1, entry["nodes"].size() - 1 - lost, -1):
		if i < 0:
			break
		var p: Vector3 = entry["pos"][i]
		var wreck := Node3D.new()
		var spr := Sprite3D.new()
		spr.texture = _texture(entry["art"], SIDE_ART.get(u.side, "ger"))
		spr.pixel_size = PIECE_SIZE[entry["art"]] / maxf(spr.texture.get_width(), spr.texture.get_height())
		spr.rotation.x = -PI / 2.0
		spr.position.y = 0.03
		spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		spr.modulate = Color(0.22, 0.2, 0.18)
		wreck.add_child(spr)
		wreck.position = p
		wreck.rotation.y = entry["yaw"] + 0.3
		_fx_root.add_child(wreck)
		_craters.append(wreck)
		for k in 4:
			_spawn_smoke(p + Vector3(0, 0.3, 0), 3.0 + k * 1.2, 0.5 + k * 0.15)


func _texture(art: String, nation: String) -> Texture2D:
	var key := "%s_%s" % [art, nation]
	if not _textures.has(key):
		_textures[key] = load("res://assets/units/unit_%s_%s_top.png" % [art, nation])
	return _textures[key]


# --- 포탄 -------------------------------------------------------------------

## 계산 쪽 포탄 목록을 따라가며, 새 포탄은 쏜 자리에서 포물선으로 날리고 사라진 포탄은 터뜨린다.
func _sync_shells(now: float) -> void:
	var live := {}
	for s in battle.shells:
		var a: BattleUnit = s["attacker"]
		var key := "%d|%s|%s" % [s["land_tick"], s["point"], a.id]
		live[key] = true
		if _shells.has(key):
			continue
		var w: WeaponType = s["weapon"]
		var from := Vector3(a.center.x, 0.4, a.center.y)
		var to := Vector3(s["point"].x, 0.0, s["point"].y)
		var dist := from.distance_to(to)
		# 쏜 부대가 안 보이면 쏜 자리를 드러내지 않도록 떨어지는 마지막 부분만 보여 준다.
		var shown_from := 0.0 if screen.is_shown(a) else 0.65
		var mesh := SphereMesh.new()
		mesh.radius = 0.13
		mesh.height = 0.26
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.material_override = _color_mat(Color(1.0, 0.85, 0.4), true)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_fx_root.add_child(node)
		# 박격포는 높이 솟았다가 거의 수직으로 떨어지고, 직사포 고폭탄은 낮게 날아간다.
		# 실제 81mm 박격포탄은 수백 m까지 솟지만, 판에서는 화면에 들어오게 낮춰 그린다.
		var apex := minf(dist * 0.35 + 1.5, 9.0) if w.indirect else dist * 0.04
		_shells[key] = {"node": node, "from": from, "to": to, "start": now - 0.0001, "land": float(s["land_tick"]), "apex": apex, "indirect": w.indirect, "blast": w.blast_tiles, "shown_from": shown_from}
		if screen.is_shown(a):
			_spawn_flash(from + Vector3(0, 0.2, 0), 0.35)
	for key in _shells.keys():
		var sh: Dictionary = _shells[key]
		if not live.has(key):
			_explode(sh["to"], sh["blast"])
			sh["node"].queue_free()
			_shells.erase(key)
			continue
		var f := _shell_frac(sh, now)
		sh["node"].position = _arc(sh, f)
		sh["node"].visible = f >= sh["shown_from"]


func _shell_frac(sh: Dictionary, now: float) -> float:
	return clampf((now - sh["start"]) / maxf(sh["land"] - sh["start"], 0.001), 0.0, 1.0)


func _arc(sh: Dictionary, f: float) -> Vector3:
	var p: Vector3 = sh["from"].lerp(sh["to"], f)
	p.y += sh["apex"] * 4.0 * f * (1.0 - f)
	return p


func _explode(at: Vector3, blast: int) -> void:
	var r := 0.6 + blast * 0.35
	_spawn_flash(at + Vector3(0, 0.15, 0), r)
	for k in 3:
		_spawn_smoke(at + Vector3(randf_range(-0.2, 0.2), 0.2, randf_range(-0.2, 0.2)), 1.6 + k * 0.4, r * 0.6)
	var crater := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = r * 0.3
	disc.bottom_radius = r * 0.3
	disc.height = 0.01
	disc.radial_segments = 12
	crater.mesh = disc
	crater.material_override = _color_mat(Color(0.22, 0.18, 0.14, 0.3), false, true)
	crater.position = at + Vector3(0, 0.006, 0)
	crater.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_root.add_child(crater)
	_craters.append(crater)
	while _craters.size() > MAX_CRATERS:
		_craters.pop_front().queue_free()


func _spawn_flash(at: Vector3, size: float) -> void:
	var node := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 10
	mesh.rings = 5
	node.mesh = mesh
	node.material_override = _color_mat(Color(1.0, 0.7, 0.25, 1.0), true, true)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	node.scale = Vector3.ONE * 0.01
	_fx_root.add_child(node)
	_effects.append({"node": node, "age": 0.0, "life": 0.35, "kind": "flash", "grow": size})


func _spawn_smoke(at: Vector3, life: float, size: float) -> void:
	var node := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 8
	mesh.rings = 4
	node.mesh = mesh
	node.material_override = _color_mat(Color(0.55, 0.53, 0.5, 0.45), false, true)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	node.scale = Vector3.ONE * size * 0.3
	_fx_root.add_child(node)
	_effects.append({"node": node, "age": 0.0, "life": life, "kind": "smoke", "grow": size})


func _update_effects(delta: float) -> void:
	for i in range(_effects.size() - 1, -1, -1):
		var fx := _effects[i]
		fx["age"] += delta
		var f: float = fx["age"] / fx["life"]
		var node: MeshInstance3D = fx["node"]
		if f >= 1.0:
			node.queue_free()
			_effects.remove_at(i)
			continue
		var mat: StandardMaterial3D = node.material_override
		if fx["kind"] == "flash":
			node.scale = Vector3.ONE * fx["grow"] * (0.3 + f)
			mat.albedo_color.a = 1.0 - f
		else:
			node.scale = Vector3.ONE * fx["grow"] * (0.3 + f * 1.2)
			node.position.y += delta * 0.35
			mat.albedo_color.a = 0.45 * (1.0 - f) * (1.0 - f)


# --- 사격선·포탄 꼬리 ------------------------------------------------------------

func _draw_lines(now: float) -> void:
	_lines_mesh.clear_surfaces()
	var any := false
	var cam_pos := _camera.global_position
	for u in battle.units:
		if not u.is_alive() or not screen.is_shown(u) or u.last_target == "":
			continue
		var age: float = now - u.last_fire_tick
		if age > FIRE_LINE_TICKS:
			continue
		var t: BattleUnit = battle.unit_by_id(u.last_target)
		if t == null or not t.is_alive() or not screen.is_shown(t):
			continue
		if not any:
			_lines_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
			any = true
		var c := Color(1.0, 0.9, 0.3) if u.side == screen.PLAYER_SIDE else Color(1.0, 0.5, 0.15)
		# 예광탄: 쏜 자리에서 표적까지 짧은 빛줄기가 날아간다. 옅은 선은 누가 누구를 쏘는지 남겨 둔다.
		var a := Vector3(u.center.x, 0.35, u.center.y)
		var b := Vector3(t.center.x, 0.3, t.center.y)
		var k := clampf(age / 2.0, 0.0, 1.0)
		var faint := c
		faint.a = 0.25 * (1.0 - age / (FIRE_LINE_TICKS + 1))
		_ribbon(a, b, 0.02, faint, cam_pos)
		if k < 1.0:
			_ribbon(a.lerp(b, maxf(0.0, k - 0.25)), a.lerp(b, k), 0.05, c, cam_pos)
	for key in _shells:
		var sh: Dictionary = _shells[key]
		var f := _shell_frac(sh, now)
		var tail: float = maxf(sh["shown_from"], f - 0.3)
		if f <= tail:
			continue
		var steps := 6
		for i in steps:
			var a := _arc(sh, lerpf(tail, f, float(i) / steps))
			var b := _arc(sh, lerpf(tail, f, float(i + 1) / steps))
			if a.is_equal_approx(b):
				continue
			if not any:
				_lines_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
				any = true
			_ribbon(a, b, 0.05, Color(1.0, 0.95, 0.8, 0.15 + 0.6 * float(i + 1) / steps), cam_pos)
	if any:
		_lines_mesh.surface_end()


## 카메라를 향해 돌린 얇은 띠 하나 (선 굵기를 화면에서 보이게).
func _ribbon(a: Vector3, b: Vector3, width: float, c: Color, cam_pos: Vector3) -> void:
	var dir := (b - a).normalized()
	var side := dir.cross((cam_pos - a).normalized()).normalized() * width
	_lines_mesh.surface_set_color(c)
	for v in [a - side, a + side, b + side, a - side, b + side, b - side]:
		_lines_mesh.surface_add_vertex(v)


# --- 카메라와 입력 -------------------------------------------------------------

func _update_camera() -> void:
	cam_pitch = clampf(cam_pitch, deg_to_rad(25.0), deg_to_rad(88.0))
	cam_dist = clampf(cam_dist, 6.0, 120.0)
	if battle != null:
		cam_target.x = clampf(cam_target.x, 0.0, battle.map.width)
		cam_target.z = clampf(cam_target.z, 0.0, battle.map.height)
	var offset := Vector3(0, sin(cam_pitch), cos(cam_pitch)) * cam_dist
	offset = offset.rotated(Vector3.UP, cam_yaw)
	_camera.position = cam_target + offset
	_camera.look_at(cam_target, Vector3.UP)


## 화면의 한 점이 가리키는 땅 위 칸 좌표. 땅에 닿지 않으면 null.
func ground_at(screen_pos: Vector2):
	var from := _camera.project_ray_origin(screen_pos)
	var dir := _camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return null
	var t := -from.y / dir.y
	if t < 0.0:
		return null
	var p := from + dir * t
	return Vector2(p.x, p.z)


func _pan(rel: Vector2) -> void:
	var scale := cam_dist * 0.0018
	var right := Vector3.RIGHT.rotated(Vector3.UP, cam_yaw)
	var fwd := Vector3.FORWARD.rotated(Vector3.UP, cam_yaw)
	cam_target -= right * rel.x * scale
	cam_target += fwd * rel.y * scale
	_update_camera()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
	elif event is InputEventScreenDrag:
		if _touches.size() >= 2 and _touches.has(event.index):
			var other_pos: Vector2
			for i in _touches:
				if i != event.index:
					other_pos = _touches[i]
			var before: Vector2 = _touches[event.index] - other_pos
			var after: Vector2 = event.position - other_pos
			if after.length() > 1.0:
				cam_dist *= before.length() / after.length()
				cam_yaw -= before.angle_to(after)
				_update_camera()
			_dragged = true
		_touches[event.index] = event.position
	elif event is InputEventMouseButton:
		_on_mouse_button(event)
	elif event is InputEventMouseMotion and _press_pos != null:
		if _touches.size() >= 2:
			return
		if not _dragged and event.position.distance_to(_press_pos) < 6.0:
			return
		_dragged = true
		if _press_button == MOUSE_BUTTON_LEFT:
			_pan(event.relative)
		else:
			cam_yaw -= event.relative.x * 0.008
			cam_pitch += event.relative.y * 0.006
			_update_camera()
	accept_event()


func _on_mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				cam_dist *= 0.9
				_update_camera()
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				cam_dist /= 0.9
				_update_camera()
		MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
			if event.pressed:
				_press_pos = event.position
				_press_button = event.button_index
				_dragged = false
				return
			if _press_pos == null or event.button_index != _press_button:
				return
			_press_pos = null
			if _dragged or _touches.size() >= 2:
				_dragged = false
				return
			var p = ground_at(event.position)
			if p == null:
				return
			if event.button_index == MOUSE_BUTTON_LEFT:
				screen.click_at(p, event.shift_pressed)
			elif event.button_index == MOUSE_BUTTON_RIGHT:
				screen.command_at(p, event.shift_pressed, event.ctrl_pressed)
