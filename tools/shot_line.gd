extends SceneTree
## 전선 창 스크린샷 (시험용). 전선만 긋고, + 로 부대를 넣고, 목록에서 골라 빼는 순서로 찍는다.
## xvfb-run -a -s "-screen 0 1280x860x24" godot --rendering-driver opengl3 -s tools/shot_line.gd -- <저장 폴더>

var screen
var out_dir := "user://"
var frames := 0
var line: FrontLine


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	screen = load("res://scenes/main.tscn").instantiate()
	root.add_child(screen)
	_run()


func _shot(name: String) -> void:
	screen.queue_redraw()
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name))
	print("saved ", name)


func _run() -> void:
	for i in 3:
		await process_frame
	var b: Battle = screen.battle
	# 1. 부대를 고르지 않고 전선 긋기.
	screen._set_mode(screen.Mode.DRAW_LINE)
	screen.draft = PackedVector2Array([Vector2(8, 36), Vector2(30, 33), Vector2(52, 36)])
	screen.finish_draft()
	line = screen.picked_line
	await _shot("line_1_empty.png")
	# 2. + 를 누르고 지도에서 전차 하나를 누른다.
	screen._line_plus_pressed()
	screen.click_at(b.unit_by_id("p_tank1").center)
	await _shot("line_2_add_one.png")
	# 3. 하나 더 넣으면 자리가 다시 나뉜다.
	screen.click_at(b.unit_by_id("p_tank2").center)
	screen.click_at(b.unit_by_id("p_inf3").center)
	await _shot("line_3_add_more.png")
	# 4. + 를 끄고 목록에서 하나를 고른 다음 − 로 뺀다.
	screen._line_plus_pressed()
	screen._line_row_pressed(line.units[1])
	await _shot("line_4_pick_row.png")
	screen._line_minus_pressed()
	await _shot("line_5_removed.png")
	quit()
