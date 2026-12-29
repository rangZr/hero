class_name StrategyMap
extends Node2D

@export var map_size := Vector2i(40, 24)
@export var start_cell := Vector2i(4, 10)
@export var enemy_start_cell := Vector2i(14, 10)
@export var blocked_cells: Array[Vector2i] = []
@export_range(0.06, 1.0, 0.01) var seconds_per_step := 0.18

@onready var meadow: StrategyMeadow = $Meadow
@onready var terrain: StrategyTerrain = $Terrain
@onready var route: StrategyRoute = $Route
@onready var token: StrategyArmy = $Army
@onready var enemy_token: StrategyArmy = $Enemy
@onready var camera: StrategyCamera = $Camera
@onready var hud: StrategyHUD = $HUD

var movement: StrategyMovementSystem
var turns := StrategyTurnSystem.new()
var saves := StrategySaveSystem.new()
var restore_on_start := false
var restore_slot := StrategySaveSystem.MANUAL
var selected := true


func _ready() -> void:
	hud.command.connect(_command)
	get_viewport().size_changed.connect(_resize)
	if restore_on_start and load_game(restore_slot):
		return
	map_size = map_size.clampi(1, StrategySaveSystem.MAX_SIDE)
	var start := start_cell.clamp(Vector2i.ZERO, map_size - Vector2i.ONE)
	# 自定义起点和尺寸时，出生格优先于测试地形。
	var obstacles: Array[Vector2i] = []
	for cell in blocked_cells:
		if cell != start:
			obstacles.append(cell)
	var march := StrategyMovementSystem.new(map_size, StrategyArmyData.starting_at(start), seconds_per_step, obstacles)
	var zoom := 1.0
	if march.set_opponent(StrategyArmyData.enemy_at(enemy_start_cell)):
		# 默认镜头仍以我军为中心，横向留出足够空间显示敌军和军旗。
		var distance := absf(StrategyRoute.center(enemy_start_cell).x - StrategyRoute.center(start).x)
		zoom = minf(1.0, (get_viewport_rect().size.x * 0.5 - 104.0) / maxf(1.0, distance))
	else:
		hud.notify("敌军出生格不可用，本局未放置敌军")
	_setup(march, StrategyRoute.center(start), zoom)
	_refresh()


func _setup(march: StrategyMovementSystem, focus: Vector2, zoom: float) -> void:
	if movement != null:
		movement.contact_reached.disconnect(_on_contact)
	movement = march
	movement.seconds_per_step = seconds_per_step
	movement.contact_reached.connect(_on_contact)
	blocked_cells.assign(movement.grid.blocked.keys())
	terrain.setup(movement.grid)
	route.movement = movement
	route.set_hover(StrategyMovementSystem.NO_CELL)
	hud.show_hover(StrategyMovementSystem.NO_CELL)
	var pixels := Vector2(map_size) * StrategyRoute.CELL
	meadow.setup(pixels)
	camera.setup(pixels, focus, zoom)


func _resize() -> void:
	camera.focus_on(camera.position)


func _process(delta: float) -> void:
	if movement.revalidate():
		_target_changed()
	if movement.state == StrategyMovementSystem.State.MARCHING:
		var previous := movement.army.cell
		movement.advance(delta)
		if movement.army.cell != previous or movement.state != StrategyMovementSystem.State.MARCHING:
			_refresh()
		else:
			_sync_token()
		if camera.following:
			camera.focus_on(token.position)
	else:
		var cell := _pick_cell(get_local_mouse_position(), Input.is_key_pressed(KEY_SHIFT))
		if not selected or movement.state == StrategyMovementSystem.State.CONTACT \
				or not movement.bounds.has_point(cell) or get_viewport().gui_get_hovered_control() != null:
			cell = StrategyMovementSystem.NO_CELL
		if cell != route.hover:
			route.set_hover(cell)
			hud.show_hover(cell, movement.grid.blocked.has(cell), movement.grid.occupied.has(cell))


func set_enemy(other: StrategyArmyData) -> bool:
	if not movement.set_opponent(other):
		return false
	_target_changed()
	return true


func _target_changed() -> void:
	route.set_hover(StrategyGrid.NONE)
	hud.show_hover(StrategyGrid.NONE)
	hud.notify("目标已变化，请重新选择")
	_refresh()


func _on_contact(_order_data: StrategyEncounterSystem) -> void:
	selected = true
	hud.notify("接敌成功" if movement.army.ap >= StrategyEncounterSystem.BATTLE_COST else "已接敌 · 今日行动力不足以开战")


func _pick_cell(world: Vector2, ground_only: bool = false) -> Vector2i:
	if not ground_only and movement.opponent != null and enemy_token.visible and enemy_token.hit(world - enemy_token.position):
		return movement.opponent.cell
	return StrategyRoute.cell_at(world)


func _sync_token() -> void:
	token.position = StrategyRoute.center(movement.visual_cell())
	var moving := movement.state == StrategyMovementSystem.State.MARCHING
	var direction := Vector2(movement.route[0] - movement.army.cell) if moving else Vector2.ZERO
	var enemy := movement.opponent
	enemy_token.visible = enemy != null
	enemy_token.set_process(enemy != null)
	var side := 0
	var model_scale := 1.0
	if enemy != null:
		enemy_token.position = StrategyRoute.center(enemy.cell)
		var offset := enemy_token.position - token.position
		# 骑手高于一格。纵向相邻或交错时，按两军脚点间距缩放模型，脚点不偏移。
		model_scale = clampf(maxf(absf(offset.x) / 108.0, absf(offset.y) / 160.0), 0.375, 1.0)
		if absf(offset.x) * camera.zoom.x < 185 and absf(offset.y) < 170:
			side = 1 if offset.x >= 0 else -1
		enemy_token.z_index = 1 if offset.y >= 0 else 0
		token.z_index = 1 if offset.y < 0 else 0
		enemy_token.scale = Vector2.ONE * model_scale
		enemy_token.sync(false, false, Vector2.LEFT, camera.zoom.x * model_scale, side)
	token.scale = Vector2.ONE * model_scale
	token.sync(selected, moving, direction, camera.zoom.x * model_scale, -side)


func _refresh() -> void:
	_sync_token()
	route.visible = selected
	route.refresh()
	hud.show_state(movement, turns.day, selected)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: _command("cancel")
			KEY_SPACE: _command("focus")
			KEY_F5: _command("save")
			KEY_F9:
				if not FileAccess.file_exists(saves.path) and saves.has_weekly():
					_choose_save()
				else:
					load_game()
			_: return
	elif event is InputEventMouseButton and event.pressed:
		var world: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		match event.button_index:
			MOUSE_BUTTON_MIDDLE:
				camera.dragging = true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				camera.zoom_at(event.position, 1.18 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.18)
				_sync_token()
			MOUSE_BUTTON_LEFT:
				if movement.state != StrategyMovementSystem.State.CONTACT:
					if token.hit(world - token.position):
						selected = true
						hud.dismiss_notice()
					elif enemy_token.visible and enemy_token.hit(world - enemy_token.position):
						hud.notify("右键接敌 · Shift + 右键选择遮挡的地面")
					else:
						selected = false
						if movement.state == StrategyMovementSystem.State.PREVIEW:
							movement.cancel()
					_refresh()
			MOUSE_BUTTON_RIGHT:
				var target := _pick_cell(world, event.shift_pressed)
				if event.shift_pressed and movement.grid.occupied.has(target):
					hud.notify("敌军已占用此格")
				else:
					_order(target)
			_: return
	else:
		return
	if is_inside_tree():
		get_viewport().set_input_as_handled()


func _order(target: Vector2i) -> void:
	if movement.state == StrategyMovementSystem.State.CONTACT:
		return
	if movement.revalidate():
		_target_changed()
		return
	if not selected:
		hud.notify("先用左键选中军团")
		return
	if not movement.bounds.has_point(target):
		hud.notify("目标不在地图范围内")
		return
	hud.dismiss_notice()
	var enemy_order := movement.grid.occupied.has(target)
	var same_order := movement.encounter != null if enemy_order else \
			movement.encounter == null and target == movement.destination()
	if same_order:
		if movement.state != StrategyMovementSystem.State.MARCHING:
			_command("confirm")
		return
	if enemy_order:
		if not movement.preview_encounter():
			hud.notify("敌军附近没有可到达的接触格")
	elif not movement.preview(target):
		if target == movement.army.cell:
			hud.notify("军团已在此处")
		elif movement.grid.blocked.has(target):
			hud.notify("岩壁不可通行，请选择其他目的地")
		else:
			hud.notify("没有通往此处的路线")
	_refresh()


func _command(action: String) -> void:
	match action:
		"focus":
			selected = true
			camera.following = true
			camera.focus_on(token.position)
		"cancel":
			if movement.encounter != null:
				hud.notify("已取消接敌 · 剩余 %d 点行动力" % movement.army.ap)
			movement.cancel()
		"confirm":
			if movement.state == StrategyMovementSystem.State.CONTACT:
				return
			if movement.revalidate():
				_target_changed()
				return
			if movement.confirm():
				camera.following = true
				route.set_hover(StrategyMovementSystem.NO_CELL)
				hud.show_hover(StrategyMovementSystem.NO_CELL)
			elif movement.army.ap == 0:
				hud.notify("行动力不足，请先结束一日")
		"end_day":
			if not turns.end_day(movement):
				return
			# 仅成功过日触发，读档和刷新界面不会重写周档。
			if StrategyTurnSystem.starts_new_week(turns.day):
				if saves.save_weekly(movement, turns.day, selected, camera.position, camera.zoom.x):
					hud.notify("第 %d 日 · 已自动保存周档" % turns.day)
				else:
					hud.notify("周档保存失败 · " + saves.error)
			else:
				hud.notify("第 %d 日 · 行动力已恢复" % turns.day)
		"save":
			if saves.save_game(movement, turns.day, selected, camera.position, camera.zoom.x):
				hud.notify("已保存第 %d 日的进度" % turns.day)
			else:
				hud.notify(saves.error)
		"load":
			if saves.has_weekly():
				_choose_save()
			else:
				load_game()
			return
		"menu":
			get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
			return
	_refresh()


func _choose_save() -> void:
	# 只冻结本地图的行军和镜头，返回时可继续未完成的半步。
	set_process(false)
	set_process_unhandled_input(false)
	camera.dragging = false
	camera.set_process(false)
	var panel := StrategyLoadPanel.new()
	add_child(panel)
	panel.closed.connect(_on_save_chosen)
	panel.open(saves)


func _on_save_chosen(slot: int) -> void:
	set_process(true)
	set_process_unhandled_input(true)
	camera.set_process(true)
	if slot >= 0:
		load_game(slot)


func load_game(slot: int = StrategySaveSystem.MANUAL) -> bool:
	var snapshot := saves.load_game(slot)
	if snapshot.is_empty():
		hud.notify(saves.error)
		return false
	map_size = snapshot.size
	turns.day = snapshot.day
	selected = snapshot.selected
	_setup(snapshot.movement, snapshot.center, snapshot.zoom)
	_refresh()
	hud.notify("已载入第 %d 日的进度" % turns.day)
	return true
