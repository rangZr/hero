extends SceneTree

const Adapter = preload("res://strategy/adapters/strategy_battle_adapter.gd")
const Move = preload("res://strategy/systems/strategy_movement_system.gd")
const START := Vector2i(4, 10)
const CONTACT := Vector2i(13, 10)
const ENEMY := Vector2i(14, 10)
const CENTER := Vector2(1190, 570)
var errors: Array[String] = []


func _initialize() -> void:
	_test_contact()
	_test_rosters()
	_test_isolation()
	_test_stale()
	if errors.is_empty():
		print("S03_ADAPTER_PASS mixed=4 leadership=150 fee=1")
	quit(0 if errors.is_empty() else 1)


func _check(condition: bool, message: String) -> void:
	if not condition:
		errors.append(message)
		push_error(message)


func _move() -> StrategyMovementSystem:
	var move := Move.new(Vector2i(40, 24), StrategyArmyData.starting_at(START), 0.18, [Vector2i(4, 7)])
	move.set_opponent(StrategyArmyData.enemy_at(ENEMY))
	move.preview_encounter()
	move.confirm()
	move.advance(2)
	return move


func _capture(move: StrategyMovementSystem) -> StrategyBattleAdapter:
	return Adapter.capture(move, 7, CENTER, 0.82, true)


func _test_contact() -> void:
	var move := _move()
	var copy := _capture(move)
	_check(copy.attacker.cell == CONTACT and copy.defender.cell == ENEMY, "双方安全位置")
	_check(copy.attacker.ap == 15 and copy.defender.ap == 24 and copy.previous_cell == Vector2i(12, 10), "费用和来路")
	_check(copy.day == 7 and copy.center == CENTER and copy.zoom == 0.82 and copy.selected, "日期镜头和选中")
	_check(not copy.charge_started(move, "unknown"), "无部署不能收费")
	move.cancel()
	_check(_capture(move) == null and copy.build_request(move, 7) == null, "无主动接敌不能部署")
	move.preview_encounter()
	_check(_capture(move) == null, "仅预览不能部署")
	move.confirm()
	move.army.ap = 0
	var zero := _capture(move)
	_check(zero != null and zero.build_request(move, 7) == null and move.army.ap == 0, "零点仅允许查看")
	move.army.ap = 1
	var last := _capture(move)
	var request := last.build_request(move, 7)
	_check(request != null and move.army.ap == 1 and last.can_start(move, 7, request), "最后一点能部署")
	_check(not last.charge_started(move, "other") and move.army.ap == 1, "异号不收费")
	_check(last.charge_started(move, request.battle_id) and move.army.ap == 0, "恰好花完")
	_check(not last.charge_started(move, request.battle_id) and not last.can_start(move, 7, request), "同号只能使用一次")
	_check(last.restore_movement().army.ap == 0, "已开战安全点保留已扣费用")


func _test_rosters() -> void:
	var move := _move()
	var team := move.army.roster
	team.units.clear()
	for type in BattleUnitData.KNOWN_UNIT_TYPES:
		team.units.append(BattleUnitData.new("s_" + type, type, "player"))
	team.units.append(BattleUnitData.new("s_2", "veteran", "player"))
	team.hero.leadership_bonus = 7
	var lines := Adapter.composition(team)
	_check(lines.size() == 4 and "进阶兵（弩手） × 2" in lines, "混编按配置分组")
	_check(team.leadership_used() == 15 and team.hero.effective_leadership() == 157, "1/3/5/3 与英雄加成")
	var request := _capture(move).build_request(move, 7)
	_check(request.personnel_ids().size() == 31 and request.validate().valid, "混编和非对称名单")
	team.units.clear()
	_check(_capture(move).build_request(move, 7).personnel_ids().size() == 26, "只有英雄仍可进场")
	for invalid in ["空英雄编号", "重复兵号", "敌我英雄重号", "兵将重号", "军团重号", "未知兵种", "额外英雄", "控制模式", "错误阵营", "领导力超限"]:
		move = _move()
		team = move.army.roster
		var enemy := move.opponent.roster
		match invalid:
			"空英雄编号": team.hero.hero_id = " "
			"重复兵号": team.units[0].unit_id = team.units[1].unit_id
			"敌我英雄重号": team.hero.hero_id = enemy.hero.hero_id
			"兵将重号": team.units[0].unit_id = enemy.hero.hero_id
			"军团重号": team.army_id = enemy.army_id
			"未知兵种": enemy.units[1].unit_type_id = "unknown"
			"额外英雄": enemy.units[0].is_hero = true
			"控制模式": enemy.control_mode = "player"
			"错误阵营": enemy.units[0].faction_id = "player"
			"领导力超限": team.hero.base_leadership = 23
		_check(_capture(move) == null and move.army.ap == 15, "无效名单 " + invalid)


func _test_isolation() -> void:
	var move := _move()
	move.army.roster.hero.skill_ids.append("rally")
	move.army.health[move.army.roster.units[0].unit_id] = 18.75
	var snapshot := _capture(move)
	var request := snapshot.build_request(move, 7)
	var id := request.battle_id
	_check(not id.is_empty() and request.source == "campaign" and request.schema_version == 2, "会战标识和来源")
	_check(request.rules_version == "battle_v0.2" and request.roster_version == "roster_v1", "原接口版本")
	_check(request.validate().valid and request.personnel_ids().size() == 50 and request.map_size == Vector2(64, 64), "草地会战")
	var decoded := BattleRequestCodec.from_dict(request.to_dict())
	_check(decoded.valid and decoded.warnings.is_empty() and decoded.request.to_dict() == request.to_dict(), "现有编解码往返")
	var soldier_id := move.army.roster.units[0].unit_id
	_check(request.metadata.campaign_health.size() == 50 and request.metadata.campaign_health[soldier_id] == 18.75, "请求保留受损人员生命")
	request.metadata.campaign_health[soldier_id] = 100.0
	_check(not snapshot.can_start(move, 7, request) and move.army.health[soldier_id] == 18.75, "篡改生命不污染快照或进场")
	request.metadata.campaign_health[soldier_id] = 18.75
	_check(snapshot.build_request(move, 7) == null and _capture(move).build_request(move, 7).battle_id != id, "单次请求和重进新编号")
	request.armies[0].hero.skill_ids.clear()
	request.armies[1].units[0].unit_id = "changed"
	_check(not snapshot.can_start(move, 7, request) and snapshot.matches_map(move, 7), "战场副本被修改不影响安全点")
	_check(move.army.roster.hero.skill_ids == ["rally"] and move.opponent.roster.units[0].unit_id != "changed", "隔离原名单")
	move.army.roster.units.clear()
	move.opponent.cell += Vector2i.DOWN
	var restored := snapshot.restore_movement()
	_check(restored.army.roster.units.size() == 24 and restored.army.ap == 15 and restored.army.cell == CONTACT, "恢复原名单和行军费用")
	_check(restored.opponent.cell == ENEMY and restored.grid.occupied.has(ENEMY) and not restored.grid.walkable(Vector2i(4, 7)), "地形和占格")
	_check(restored.encounter == null and restored.state == Move.State.IDLE, "恢复后解除意图")
	restored.army.roster.units.clear()
	_check(snapshot.attacker.roster.units.size() == 24, "恢复副本隔离")


func _test_stale() -> void:
	for change in ["日期", "来路", "位置", "目标", "点数", "名单", "兵种", "生命", "取消"]:
		var move := _move()
		var locked := _capture(move)
		var request := locked.build_request(move, 7)
		var earlier := _capture(move)
		var day := 7
		match change:
			"日期": day += 1
			"来路": move.encounter.previous_cell += Vector2i.UP
			"位置": move.army.cell += Vector2i.UP
			"目标": move.opponent.cell += Vector2i.UP
			"点数": move.army.ap -= 1
			"名单": move.army.roster.units[0].unit_id = "new_id"
			"兵种": move.opponent.roster.units[0].unit_type_id = "elite"
			"生命": move.opponent.health[move.opponent.roster.hero.hero_id] = 125.0
			"取消": move.cancel()
		_check(earlier.build_request(move, day) == null and not locked.can_start(move, day, request), "拒绝失效 " + change)
		_check(not earlier.charged and not locked.charged, "未开始不收开战费 " + change)
