class_name StrategyMap
extends Node2D

const CAMPAIGN_BATTLE := preload("res://strategy/scenes/strategy_battle.tscn")

@export var map_size := Vector2i(40, 24)
@export var start_cell := Vector2i(4, 10)
@export var enemy_start_cell := Vector2i(14, 10)
@export var blocked_cells: Array[Vector2i] = []
@export_range(0.06, 1.0, 0.01) var seconds_per_step := 0.18
@export var enemy_ai_enabled := true

@onready var world: Node2D = $World
@onready var meadow: StrategyMeadow = $World/Meadow
@onready var terrain: StrategyTerrain = $World/Terrain
@onready var route: StrategyRoute = $World/Route
@onready var token: StrategyArmy = $World/Army
@onready var enemy_token: StrategyArmy = $World/Enemy
@onready var camera: StrategyCamera = $Camera
@onready var hud: StrategyHUD = $HUD

var movement: StrategyMovementSystem
var turns := StrategyTurnSystem.new()
var saves := StrategySaveSystem.new()
var restore_on_start := false
var restore_slot := StrategySaveSystem.MANUAL
var selected := true
var prebattle: StrategyPrebattlePanel
var battle: StrategyBattleSession
var checkpoint: StrategyBattleAdapter
var pending_result: BattleResult
var report_panel: StrategySettlementPanel
var enemy_turn: StrategyEnemyAI
var army_panel: StrategyHealthPanel
var _return_frame := -1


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
	if camera.enabled:
		camera.focus_on(camera.position)


func _process(delta: float) -> void:
	if enemy_turn != null:
		_advance_enemy(delta)
		return
	if movement.army.disbanded:
		return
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
	if battle != null or report_panel != null or army_panel != null or enemy_turn != null or not movement.set_opponent(other):
		return false
	if prebattle != null:
		_close_prebattle()
		movement.cancel()
		checkpoint = null
	_target_changed()
	return true


func _target_changed() -> void:
	route.set_hover(StrategyGrid.NONE)
	hud.show_hover(StrategyGrid.NONE)
	hud.notify("目标已变化，请重新选择")
	_refresh()


func _on_contact(_order_data: StrategyEncounterSystem) -> void:
	selected = true
	# 到达信号在本帧镜头更新前发出。先对齐终点，安全点才会保留最后一格的镜头。
	if camera.following or movement.defending():
		camera.focus_on(StrategyRoute.center(movement.army.cell))
	if movement.defending():
		hud.notify("敌军来袭，我军防守不消耗行动力")
	else:
		hud.notify("接敌成功" if movement.army.ap >= StrategyEncounterSystem.BATTLE_COST else "已接敌 · 今日行动力不足以开战")
	_show_prebattle()


func _show_prebattle() -> void:
	if checkpoint != null:
		return
	checkpoint = StrategyBattleAdapter.capture(movement, turns.day, camera.position, camera.zoom.x, selected)
	if checkpoint == null:
		movement.cancel()
		hud.notify("接敌位置或名单无效，请重新选择")
		return
	# 只停地图子树。弹窗和战役战场分别有自己的处理模式，不暂停整个 SceneTree。
	camera.dragging = false
	process_mode = Node.PROCESS_MODE_DISABLED
	hud.hide()
	prebattle = StrategyPrebattlePanel.new()
	prebattle.back_requested.connect(_command.bind("cancel"))
	prebattle.deploy_requested.connect(_deploy)
	prebattle.save_requested.connect(_command.bind("save"))
	prebattle.end_day_requested.connect(_command.bind("end_day"))
	add_child(prebattle)
	prebattle.open(checkpoint)


func _close_prebattle(resume := true) -> void:
	prebattle.hide()
	prebattle.set_process_input(false)
	prebattle.queue_free()
	prebattle = null
	if resume:
		_resume_map()


func _resume_map() -> void:
	_return_frame = Engine.get_process_frames()
	process_mode = Node.PROCESS_MODE_INHERIT
	hud.show()


func _deploy() -> void:
	if prebattle == null or prebattle.deploy_button.disabled:
		return
	var request := checkpoint.build_request(movement, turns.day)
	if request == null:
		_command("cancel")
		_target_changed()
		return
	_close_prebattle(false)
	world.hide()
	camera.enabled = false
	battle = CAMPAIGN_BATTLE.instantiate()
	battle.configure_battle_request(request)
	battle.authorize_start = _authorize_start
	battle.battle_started.connect(_on_battle_started)
	battle.return_requested.connect(_return_from_battle, CONNECT_ONE_SHOT)
	add_child(battle)
	if not battle.deployment_valid():
		_return_from_battle(null)
		hud.notify("部署名单校验失败，已返回接敌位置")


func _authorize_start(request: BattleRequest) -> bool:
	return battle != null and checkpoint.can_start(movement, turns.day, request)


func _on_battle_started(battle_id: String) -> void:
	if battle != null and not battle.deployment_mode:
		checkpoint.charge_started(movement, battle_id)


func _return_from_battle(result: BattleResult) -> void:
	if battle == null:
		return
	if checkpoint.charged and result == null:
		return
	if result != null and (not checkpoint.charged or result.battle_id != battle.current_request.battle_id):
		return
	pending_result = result
	battle.release_scene()
	battle = null
	camera.enabled = true
	world.show()
	hud.dismiss_notice()
	if pending_result == null:
		_restore_checkpoint()
		checkpoint = null
		_refresh()
		_resume_map()
		hud.notify("已取消部署 · 剩余 %d 点行动力" % movement.army.ap)
	else:
		camera.setup(camera.map_pixels, checkpoint.center, checkpoint.zoom)
		_settle_battle()


func _settle_battle() -> void:
	if pending_result == null or checkpoint == null or report_panel != null:
		return
	var decision := StrategyBattleSettlement.submit(pending_result, checkpoint, movement, turns.day, saves)
	if not decision.valid:
		report_panel = StrategySettlementPanel.new()
		report_panel.retry_requested.connect(_retry_settlement, CONNECT_ONE_SHOT)
		report_panel.abandon_requested.connect(_abandon_battle, CONNECT_ONE_SHOT)
		add_child(report_panel)
		report_panel.open_failure(decision.error, decision.status == "write_failed")
		return
	if decision.status == "accepted":
		selected = checkpoint.selected and not decision.movement.army.disbanded
		_setup(decision.movement, checkpoint.center, checkpoint.zoom)
		_refresh()
	checkpoint = null
	_show_report(false)


func _retry_settlement() -> void:
	_remove_report()
	_settle_battle()


func _abandon_battle() -> void:
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func _show_report(reviewing: bool) -> void:
	if report_panel != null or movement.history.count() == 0:
		return
	camera.dragging = false
	process_mode = Node.PROCESS_MODE_DISABLED
	hud.hide()
	report_panel = StrategySettlementPanel.new()
	report_panel.closed.connect(_close_report, CONNECT_ONE_SHOT)
	add_child(report_panel)
	report_panel.open(movement.history, reviewing)


func _remove_report() -> void:
	report_panel.hide()
	report_panel.set_process_input(false)
	report_panel.queue_free()
	report_panel = null


func _close_report() -> void:
	_remove_report()
	pending_result = null
	_resume_map()


func _show_army() -> void:
	if movement.army.disbanded:
		return
	camera.dragging = false
	process_mode = Node.PROCESS_MODE_DISABLED
	hud.hide()
	army_panel = StrategyHealthPanel.new()
	army_panel.closed.connect(_close_army, CONNECT_ONE_SHOT)
	add_child(army_panel)
	army_panel.open(movement.army)


func _close_army() -> void:
	army_panel.hide()
	army_panel.set_process_input(false)
	army_panel.queue_free()
	army_panel = null
	_resume_map()


func _restore_checkpoint() -> void:
	if checkpoint.matches_map(movement, turns.day):
		movement.cancel()
		camera.setup(camera.map_pixels, checkpoint.center, checkpoint.zoom)
	else:
		var restored := checkpoint.restore_movement()
		map_size = restored.bounds.size
		_setup(restored, checkpoint.center, checkpoint.zoom)
	turns.day = checkpoint.day
	selected = checkpoint.selected


func _pick_cell(world: Vector2, ground_only: bool = false) -> Vector2i:
	if not ground_only and movement.opponent != null and enemy_token.visible and enemy_token.hit(world - enemy_token.position):
		return movement.opponent.cell
	return StrategyRoute.cell_at(world)


func _sync_token() -> void:
	token.visible = not movement.army.disbanded
	token.set_process(token.visible)
	token.position = StrategyRoute.center(movement.visual_cell())
	var moving := movement.state == StrategyMovementSystem.State.MARCHING
	var direction := Vector2(movement.route[0] - movement.army.cell) if moving else Vector2.ZERO
	var enemy := movement.opponent
	enemy_token.visible = enemy != null
	enemy_token.set_process(enemy != null)
	var side := 0
	var model_scale := 1.0
	if enemy != null:
		enemy_token.position = StrategyRoute.center(enemy_turn.march.visual_cell() if enemy_turn != null else Vector2(enemy.cell))
		var offset := enemy_token.position - token.position
		# 骑手高于一格。纵向相邻或交错时，按两军脚点间距缩放模型，脚点不偏移。
		if token.visible:
			model_scale = clampf(maxf(absf(offset.x) / 108.0, absf(offset.y) / 160.0), 0.375, 1.0)
		if token.visible and absf(offset.x) * camera.zoom.x < 185 and absf(offset.y) < 170:
			side = 1 if offset.x >= 0 else -1
		enemy_token.z_index = 1 if offset.y >= 0 else 0
		token.z_index = 1 if offset.y < 0 else 0
		enemy_token.scale = Vector2.ONE * model_scale
		var advancing := enemy_turn != null and enemy_turn.march.state == StrategyMovementSystem.State.MARCHING
		var facing := Vector2(enemy_turn.march.route[0] - enemy.cell) if advancing else Vector2.LEFT
		enemy_token.sync(false, advancing, facing, camera.zoom.x * model_scale, side)
	token.scale = Vector2.ONE * model_scale
	token.sync(selected, moving, direction, camera.zoom.x * model_scale, -side)


func _refresh() -> void:
	_sync_token()
	route.visible = selected and enemy_turn == null and not movement.army.disbanded
	if route.visible:
		route.refresh()
	hud.show_state(movement, turns.day, selected)


func _unhandled_input(event: InputEvent) -> void:
	if enemy_turn != null:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: _command("cancel")
			KEY_SPACE: _command("focus")
			KEY_F5: _command("save")
			KEY_F9:
				if not FileAccess.file_exists(saves.path) and saves.has_automatic():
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
				if movement.army.disbanded or Engine.get_process_frames() == _return_frame or event.double_click:
					return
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
	if checkpoint != null or report_panel != null or army_panel != null or enemy_turn != null \
			or movement.army.disbanded or movement.state == StrategyMovementSystem.State.CONTACT:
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
	if enemy_order and not movement.encounter_blocker().is_empty():
		hud.notify(movement.encounter_blocker())
		return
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
	if battle != null or report_panel != null or army_panel != null or enemy_turn != null:
		return
	if movement.army.disbanded and action not in ["save", "load", "report", "menu"]:
		return
	if prebattle != null:
		if action not in ["save", "cancel", "end_day"]:
			return
		if not checkpoint.matches_map(movement, turns.day):
			_close_prebattle()
			_restore_checkpoint()
			checkpoint = null
			_target_changed()
			return
		if action == "end_day" and (movement.defending() or movement.army.ap >= StrategyEncounterSystem.BATTLE_COST):
			return
		if action == "cancel":
			_close_prebattle()
			checkpoint = null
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
			if prebattle != null:
				_close_prebattle()
				checkpoint = null
			if enemy_ai_enabled:
				enemy_turn = StrategyEnemyAI.plan(movement)
			if enemy_turn == null:
				_finish_day_change("")
			else:
				camera.dragging = false
				camera.set_process(false)
				route.set_hover(StrategyGrid.NONE)
				hud.show_hover(StrategyGrid.NONE)
				_refresh()
				hud.lock_for_enemy(enemy_turn.notice)
				_advance_enemy(0.0)
			return
		"save":
			if saves.save_game(movement, turns.day, selected, camera.position, camera.zoom.x):
				hud.notify("已保存第 %d 日的进度" % turns.day)
			else:
				hud.notify(saves.error)
			if prebattle != null:
				prebattle.notice.text = hud.message.text
		"load":
			if saves.has_automatic():
				_choose_save()
			else:
				load_game()
			return
		"report":
			_show_report(true)
			return
		"army":
			_show_army()
			return
		"menu":
			get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
			return
	_refresh()


func _advance_enemy(delta: float) -> void:
	if not enemy_turn.advance(movement, delta):
		_sync_token()
		return
	var notice := enemy_turn.notice
	enemy_turn = null
	camera.set_process(true)
	hud.unlock_after_enemy()
	_finish_day_change(notice)


## 周档记录回血、敌军行动及可能发生的被动防守；读档时不重跑任何一项。
func _finish_day_change(notice: String) -> void:
	var message := "第 %d 日 · " % turns.day
	if StrategyTurnSystem.starts_new_week(turns.day):
		if saves.save_weekly(movement, turns.day, selected, camera.position, camera.zoom.x):
			message += "已自动保存周档"
		else:
			message += "周档保存失败 · " + saves.error
	else:
		message += "行动力已恢复"
	if not notice.is_empty():
		message += " · " + notice
	hud.notify(message)
	if prebattle != null:
		prebattle.notice.text = message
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
	if checkpoint != null or report_panel != null or army_panel != null or enemy_turn != null:
		return false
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
	if movement.state == StrategyMovementSystem.State.CONTACT:
		_show_prebattle()
	return true
