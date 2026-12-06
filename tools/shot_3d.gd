extends SceneTree
## 3D 판 화면 스크린샷 (시험용). "초보 계획" 명령으로 전투를 돌리며 몇 장 찍는다.
## xvfb-run godot --rendering-driver opengl3 -s tools/shot_3d.gd -- <저장 폴더>

var screen
var out_dir := "user://"
var frames := 0
var shots := 0
var plan := [
	# [찍을 조건 이름, 파일 이름, 카메라 설정 (yaw 도, pitch 도, 거리, 목표 x, 목표 z)]
	["start", "3d_1_start.png", [0, 55, 0, 0, 0]],
	["shells", "3d_2_mortar.png", [-90, 12, 34, 0, 0]],
	["late", "3d_3_battle.png", [25, 50, 30, 0, 0]],
]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	screen = load("res://scenes/main.tscn").instantiate()
	root.add_child(screen)
	process_frame.connect(_tick)


var _busy := false


func _tick() -> void:
	if _busy:
		return
	frames += 1
	if frames == 3:
		var b: Battle = screen.battle
		Orders.set_offensive(b, b.front_line("player_main"), PackedVector2Array([Vector2(14, 9), Vector2(46, 9)]))
		Orders.move(b.unit_by_id("p_tank1"), Vector2(20, 12))
		Orders.move(b.unit_by_id("p_tank2"), Vector2(40, 12))
		screen.set_view_3d(true)
	if frames < 10:
		return
	var b: Battle = screen.battle
	if shots >= plan.size() or frames > 20000 or b.winner != "":
		quit()
		return
	var step = plan[shots]
	var ready := false
	match step[0]:
		"start":
			ready = frames == 12
		"shells":
			ready = _mortar_shells() >= 2
		"late":
			ready = b.turn >= 14 and b.shells.size() > 0
	if ready:
		_busy = true
		# 찍는 동안 멈춰 두어야 포탄이 그사이 떨어지지 않는다.
		var was_paused: bool = screen.paused
		screen.paused = true
		_aim(step[2])
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img: Image = screen.get_viewport().get_texture().get_image()
		img.save_png(out_dir.path_join(step[1]))
		print("찍음: ", step[1], " 턴 ", b.turn)
		shots += 1
		screen.paused = was_paused
		_busy = false
	if not screen.running and frames > 12:
		screen.start_turn()


## 하늘 높이 떠 있는 박격포탄 수.
func _mortar_shells() -> int:
	var v: BattleView3D = screen._view3d
	var now: float = screen.battle.tick + screen._tick_accum
	var n := 0
	for k in v._shells:
		var sh: Dictionary = v._shells[k]
		var f := v._shell_frac(sh, now)
		if sh["indirect"] and f > maxf(0.35, sh["shown_from"]) and f < 0.75:
			n += 1
	return n


func _aim(c: Array) -> void:
	var v: BattleView3D = screen._view3d
	var b: Battle = screen.battle
	if c[2] > 0:
		# 날아가는 포탄 가운데쯤을 본다.
		var sum := Vector3.ZERO
		var n := 0
		for k in v._shells:
			if v._shells[k]["indirect"]:
				sum += (v._shells[k]["from"] + v._shells[k]["to"]) / 2.0
				n += 1
		if n > 0:
			sum /= n
			v.cam_target = Vector3(sum.x, 0, sum.z)
			v.cam_dist = c[2]
			v.cam_yaw = deg_to_rad(c[0])
			v.cam_pitch = deg_to_rad(c[1])
			v._update_camera()
			# 포탄은 높이 떠 있으므로 그 높이쯤을 화면 가운데에 둔다.
			v._camera.position.y += 4.0
			v._camera.look_at(v.cam_target + Vector3(0, 4.0, 0), Vector3.UP)
			return
		v.cam_dist = c[2]
	v.cam_yaw = deg_to_rad(c[0])
	v.cam_pitch = deg_to_rad(c[1])
	v._update_camera()
