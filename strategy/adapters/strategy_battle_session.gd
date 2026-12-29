class_name StrategyBattleSession
extends BattleScene

## 仅战役实例使用的生命周期。由原场景创建单位、处理部署、启动和结束战斗。
signal battle_started(battle_id: String)
signal return_requested(result: BattleResult)

var authorize_start: Callable
var _finished: BattleResult
var _leaving := false


func _ready() -> void:
	if request_override == null or request_override.source != "campaign":
		process_mode = Node.PROCESS_MODE_DISABLED
		return
	super._ready()
	_restore_health()
	ui.exit_button.text = "返回战略地图"
	ui.exit_button.tooltip_text = "放弃本次部署，保留行军费用和原名单"
	ui.set_phase("战役部署 · 开始战斗扣 %d 点行动力" % StrategyEncounterSystem.BATTLE_COST)
	if current_request.metadata.get("attacker_id") == current_request.armies[1].army_id:
		ui.set_phase("防守部署 · 敌军支付开战费")
	# 原场景先将 AI 事件合入战果，再由战役封存独立副本。
	combat_system.battle_finished.connect(_capture_result, CONNECT_ONE_SHOT)


## 仅战役版 BattleScene 在部署与战果边界接触自己的单位。原场景仍负责生成、控制和伤害。
func _restore_health() -> void:
	if not _health_matches(false):
		return
	var values: Dictionary = current_request.metadata.campaign_health
	for unit: BattleUnit in units:
		unit.health = values[unit.data.unit_id]
		unit.queue_redraw()


func _health_matches(check_current: bool) -> bool:
	var values: Variant = current_request.metadata.get("campaign_health")
	if not values is Dictionary or values.size() != units.size():
		return false
	for unit: BattleUnit in units:
		var hp: Variant = values.get(unit.data.unit_id)
		if not StrategyArmyData.valid_hp(hp, unit.max_health) or (check_current and unit.health != hp):
			return false
	return true


func enter_battle() -> void:
	# 原 _ready 只允许初始化一次，外部练习入口也不能重置正在进行的会战。
	if current_request == null and request_override != null and request_override.source == "campaign":
		super.enter_battle()


func deployment_valid() -> bool:
	return not _leaving and battle_active and deployment_mode and authorize_start.is_valid() \
		and authorize_start.call(current_request) and deployment_controller.verify_roster(current_request, units).valid \
		and _health_matches(true)


func begin_battle() -> void:
	if _leaving or not battle_active or not deployment_mode:
		return
	if not deployment_valid():
		ui.set_phase("名单或接敌状态有变，请返回战略地图")
		return
	super.begin_battle()
	if not deployment_mode and combat_system.running:
		ui.temporary_controls_panel.hide()
		battle_started.emit(current_request.battle_id)


func _capture_result(result: BattleResult) -> void:
	if combat_finished and result == current_result and result.battle_id == current_request.battle_id \
			and result.outcome in ["player_victory", "enemy_victory", "draw"]:
		_finished = result.duplicate_data()
		var health := {}
		for unit: BattleUnit in units:
			health[unit.data.unit_id] = unit.health
		_finished.statistics["campaign_health"] = health
		ui.begin_button.hide()
		ui.exit_button.text = "查看战果"
		ui.exit_button.tooltip_text = "核对双方人员并保存战后进度"
		ui.temporary_controls_panel.show()


## 部署取消不会合成练习战果。开战后只有收到正式战果才能离场。
func exit_practice() -> void:
	if _leaving or not battle_active or (not deployment_mode and _finished == null):
		return
	_leaving = true
	return_requested.emit(_finished)


func _on_main_menu_requested() -> void:
	exit_practice()


func release_scene() -> void:
	# 在队列实际释放节点前，先交还输入、相机和两个画布。
	_leaving = true
	process_mode = Node.PROCESS_MODE_DISABLED
	if camera_controller != null:
		camera_controller.enabled = false
	if ui != null:
		ui.hide()
	hide()
	queue_free()


func reenter_practice() -> void:
	# 不允许从战役中以练习入口重新生成名单。
	if deployment_mode and ui != null:
		ui.set_phase("请返回战略地图后重新接敌")
