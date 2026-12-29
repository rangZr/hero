extends SceneTree

const Settlement = preload("res://strategy/systems/strategy_battle_settlement.gd")
const History = preload("res://strategy/data/strategy_battle_history.gd")
const CONTACT := Vector2i(13, 10)
const ENEMY := Vector2i(14, 10)
const CAMERA := Vector2(1180, 620)
var save := StrategySaveSystem.new("user://s04_unit_%d.json" % OS.get_process_id())
var errors: Array[String] = []
var move: StrategyMovementSystem
var point: StrategyBattleAdapter
var request: BattleRequest
var result: BattleResult
var path: String


class InterruptedSave extends StrategySaveSystem:
	func _replace(_temp: String, _destination: String) -> Error:
		return ERR_CANT_CREATE


func _initialize() -> void:
	path = save.slot_path(save.AFTER_BATTLE)
	for file in [path, path + ".tmp", save.path, save.path + ".tmp", save.slot_path(1), save.slot_path(1) + ".tmp"]:
		if FileAccess.file_exists(file):
			push_error("同名测试档已存在")
			quit(1)
			return
	_sample_and_repeat()
	_recovery_after_losses()
	_mixed_and_scale()
	_invalid_cases()
	_movement_cases()
	_disband_cases()
	_last_point()
	_interruption()
	_corrupt_archives()
	for file in [path, path + ".tmp", save.path, save.path + ".tmp", save.slot_path(1), save.slot_path(1) + ".tmp"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)
	if errors.is_empty():
		print("S04_SETTLEMENT_PASS deployed=24 dead=3 ready=21 enrolled=21 both_disbanded=true")
	quit(0 if errors.is_empty() else 1)


func _check(ok: bool, message: String) -> void:
	if not ok:
		errors.append(message)
		push_error(message)


func _new(outcome: String, start := Vector2i(4, 10), rocks: Array[Vector2i] = []) -> void:
	move = StrategyMovementSystem.new(Vector2i(40, 24), StrategyArmyData.starting_at(start), 0.1, rocks)
	move.set_opponent(StrategyArmyData.enemy_at(ENEMY))
	_contact(outcome)


func _contact(outcome: String, day := 7) -> void:
	_check(move.preview_encounter() and move.confirm(), "建立接敌")
	move.advance(10.0)
	point = StrategyBattleAdapter.capture(move, day, CAMERA, 0.85, true)
	request = point.build_request(move, day)
	_check(point.charge_started(move, request.battle_id), "真实名单和扣费点")
	result = BattleResult.new(request.battle_id)
	result.outcome = outcome
	result.original_personnel_ids = request.personnel_ids()
	result.original_personnel_ids.reverse()
	result.statistics.campaign_health = request.metadata.campaign_health.duplicate()
	for team in request.armies:
		var hero := team.hero.hero_id
		result.surviving_ids.append(hero)
		result.hero_states[hero] = {"state": "active", "faction_id": team.faction_id,
			"health": result.statistics.campaign_health[hero], "max_health": BattleUnitData.HERO_MAX_HEALTH}
		for unit in team.units:
			result.surviving_ids.append(unit.unit_id)
	result.build_final_states()


func _down(id: String) -> void:
	result.surviving_ids.erase(id)
	result.fallen_ids.append(id)
	result.statistics.campaign_health[id] = 0.0
	if result.hero_states.has(id):
		result.hero_states[id].state = "fallen"
		result.hero_states[id].health = 0.0


func _submit() -> Dictionary:
	return Settlement.submit(result, point, move, point.day, save)


func _sample_and_repeat() -> void:
	_new("player_victory")
	var original := move.army.roster.to_dict()
	for i in 3:
		_down(move.army.roster.units[i].unit_id)
	var evacuated := move.army.roster.units[3].unit_id
	result.surviving_ids.erase(evacuated)
	result.evacuated_ids.append(evacuated)
	result.statistics.campaign_health[evacuated] = 51.5
	var routed := move.opponent.roster.units[0].unit_id
	result.surviving_ids.erase(routed)
	result.routed_ids.append(routed)
	result.statistics.campaign_health[routed] = 2.25
	result.build_final_states()
	var first := _submit()
	_check(first.valid and first.status == "accepted", "首次提交 " + str(first.get("error", "")))
	if not first.valid:
		return
	var after: StrategyMovementSystem = first.movement
	var stats := History.tally(first.report.player)
	_check(stats.deployed == 24 and stats.surviving == 20 and stats.fallen == 3 and stats.evacuated == 1, "线框战场记录")
	_check(stats.dead == 3 and stats.enrolled == 21 and stats.ready == 21 and stats.used == 21, "倒下全部阵亡，撤离仍在编")
	_check(after.army.health[evacuated] == 51.5 and after.opponent.health[routed] == 2.25, "撤离、溃逃保留当时生命")
	_check(History.tally(first.report.enemy).routed == 1 and after.opponent.ready_count() == 24, "溃逃归队")
	_check(after.army.cell == ENEMY and after.army.ap == 14 and after.opponent.cell == Vector2i(15, 10), "胜方前进和残军撤退")
	_check(after.grid.walkable(ENEMY) and not after.grid.walkable(after.opponent.cell), "更新占格")
	_check(move.army.roster.to_dict() == original and move.army.cell == CONTACT and move.history.count() == 0, "原对象未局部修改")
	var last := after.history.latest()
	first.report.player.people.clear()
	_check(after.history.latest() == last, "战报副本隔离")
	var old_file := FileAccess.get_file_as_string(path)
	var old_move := move
	var old_point := point
	_check(_submit().status == "duplicate", "重复回调仍持有旧地图，只能复用原摘要")
	var duplicate := Settlement.submit(result, null, after, 8, save)
	_check(duplicate.status == "duplicate" and duplicate.report == last and not duplicate.has("movement"), "相同战果只返回摘要")
	var conflict := result.duplicate_data()
	conflict.outcome = "draw"
	_check(Settlement.submit(conflict, point, after, 7, save).status == "conflict", "同号异果拒绝")
	_check(FileAccess.get_file_as_string(path) == old_file, "重复与冲突不重新写入")
	var reload := save.load_game(save.AFTER_BATTLE)
	_check(reload.day == 7 and reload.center == CAMERA and reload.selected and reload.army.ap == 14, "战后档恢复")
	move = reload.movement
	_check(move.army.same_personnel(after.army) and move.history.count() == 1, "战后人员与历史可读")
	_check(Settlement.submit(result, null, move, 7, save).status == "duplicate", "读档后同号去重")
	_check(Settlement.submit(conflict, null, move, 7, save).status == "conflict", "读档后同号异果")
	_check(move.preview_encounter() and move.confirm(), "尝试在下场恢复阵亡兵号")
	move.army.roster.units.append(BattleUnitData.new(result.fallen_ids[0], "militia", "player"))
	_check(StrategyBattleAdapter.capture(move, 7, CAMERA, 0.85, true) == null, "接敌前拒绝额外补员")
	move.army.roster.units.pop_back()
	move.cancel()
	var first_result := result
	_contact("player_victory")
	var field_ids := request.personnel_ids()
	_check(request.armies[0].units.size() == 21 and field_ids.has(evacuated) and field_ids.has(routed), "二战只派原可战人员")
	for id in first_result.fallen_ids:
		_check(not field_ids.has(id), "阵亡编号永久退出")
	_check(request.metadata.campaign_health[evacuated] == 51.5 and request.metadata.campaign_health[routed] == 2.25, "二战生命连续")
	var second := _submit()
	_check(second.valid and second.movement.history.count() == 2 and second.movement.army.ap == 13, "次战同日未重复扣费")
	_check(History.tally(second.report.player).enrolled == 21 and second.movement.army.health == after.army.health, "二战不补员、不回满")
	move = save.load_game(save.AFTER_BATTLE).movement
	_check(Settlement.submit(first_result, null, move, 7, save).status == "duplicate" and move.army.ap == 13, "两战后旧战号仍有效")
	var newer := FileAccess.get_file_as_string(path)
	_check(Settlement.submit(first_result, old_point, old_move, 7, save).status == "duplicate" \
		and Settlement.submit(conflict, old_point, old_move, 7, save).status == "conflict" \
		and FileAccess.get_file_as_string(path) == newer, "延迟旧回调不能覆盖更新的战后档")
	_check(save.save_game(move, 7, true, CAMERA, 0.85) and save.load_game().movement.history.count() == 2, "手动档保留两战")
	var turn := StrategyTurnSystem.new()
	turn.day = 7
	turn.end_day(move)
	_check(save.save_weekly(move, 8, true, CAMERA, 0.85) and save.load_game(1).movement.history.count() == 2, "跨周保留两战")
	_check(move.army.health[evacuated] == 71.5 and move.opponent.health[routed] == 22.25, "双方各回最大生命 20%")
	_check(move.army.ready_count() == 21 and move.opponent.ready_count() == 24, "过周无补员")


## 战后读档起步。相同的低生命，损失较少时能重返战场，重创时满血也不能凭空补兵。
func _recovery_after_losses() -> void:
	for losses in [4, 14]:
		_new("player_victory")
		for i in 3:
			_down(move.army.roster.units[i].unit_id)
		for i in move.opponent.roster.units.size():
			var id := move.opponent.roster.units[i].unit_id
			if i < losses:
				_down(id)
			else:
				result.statistics.campaign_health[id] = 5.0
		result.build_final_states()
		_check(_submit().status == "accepted", "低生命残军写入战后档")
		move = save.load_game(save.AFTER_BATTLE).movement
		var player_ids := move.army.roster.to_dict()
		var enemy_ids := move.opponent.roster.to_dict()
		var dead := result.fallen_ids.duplicate()
		_check(move.army.ready_count() == 21 and move.opponent.ready_count() == 24 - losses, "两军永久减员")
		for day in range(8, 22):
			var turn := StrategyTurnSystem.new()
			turn.day = day - 1
			_check(turn.end_day(move), "残军过日")
			var ai := StrategyEnemyAI.plan(move)
			_check(ai != null and ai.advance(move, 10.0), "执行残军日行动")
			if day == 8:
				_check(ai.intent == "withdraw" and move.opponent.cell == Vector2i(21, 10), "战后首次撤离六格")
				_check(save.save_weekly(move, day, true, CAMERA, 0.85), "保存撤退周档")
				move = save.load_game(1).movement
			else:
				_check(save.save_game(move, day, true, CAMERA, 0.85), "逐日保存残军")
				move = save.load_game().movement
			_check(move.army.roster.to_dict() == player_ids and move.opponent.roster.to_dict() == enemy_ids, "双方编号跨日、跨周、读档不变")
			var hp := move.opponent.health_snapshot()
			for soldier in move.opponent.roster.units:
				_check(hp[soldier.unit_id] == minf(100.0, 5.0 + 20.0 * (day - 7)), "敌军只恢复存活者生命")
			if losses == 4 and day == 11:
				_check(ai.intent == "pursue" and move.defending(), "恢复到足够战力才重新进攻")
				var snap := StrategyBattleAdapter.capture(move, day, CAMERA, 0.85, true)
				var next := snap.build_request(move, day)
				_check(next.personnel_ids().size() == 43, "再战只有双方原存活者")
				for id in dead:
					_check(not next.personnel_ids().has(id), "再战不复活阵亡编号")
				break
			_check(not move.defending(), "战力不足不主动进攻")
			if losses == 14 and day == 21:
				_check(ai.intent == "hold" and move.opponent.health.is_empty() and move.opponent.ready_count() == 10, "满血后仍弱势，原地待命不补员")
	print("S04_RECOVERY light=20/24 attack_day=11 heavy=10/24 hold_day=21 player=21/24")


func _mixed_and_scale() -> void:
	move = StrategyMovementSystem.new(Vector2i(40,24), StrategyArmyData.starting_at(CONTACT))
	move.set_opponent(StrategyArmyData.enemy_at(ENEMY))
	var player := move.army.roster
	player.units.clear()
	player.hero.leadership_bonus = 5
	for type in ["militia", "veteran", "elite", "ranged"]:
		player.units.append(BattleUnitData.new("special_" + type, type, "player"))
	for i in 143:
		player.units.append(BattleUnitData.new("regular%d" % i, "militia", "player"))
	for i in 126:
		move.opponent.roster.units.append(BattleUnitData.new("enemy%d" % i, "militia", "enemy"))
	_check(move.army.valid_roster() and player.leadership_used() == 155, "用满含加成的领导力")
	_contact("draw")
	for team in request.armies:
		for soldier in team.units:
			_down(soldier.unit_id)
	result.build_final_states()
	var decision := _submit()
	_check(decision.valid, "大规模混编战后档校验")
	if not decision.valid:
		return
	var restored := save.load_game(save.AFTER_BATTLE)
	var after: StrategyMovementSystem = restored.movement
	_check(request.personnel_ids().size() == 299 and after.army.ready_count() == 0 and after.opponent.ready_count() == 0, "全体士兵倒下按真实编号裁定")
	_check(after.army.health.is_empty() and after.opponent.health.is_empty(), "阵亡人员不占存活名单")
	var stats := History.tally(after.history.latest().player)
	_check(stats.dead == 147 and stats.enrolled == 0 and stats.used == 0 and after.army.roster.hero.effective_leadership() == 155, "混合兵种阵亡释放全部点数")
	_check(after.army.roster.leadership_used() == 0 and after.army.battle_roster().leadership_used() == 0, "只有英雄能出战")
	StrategyTurnSystem.new().end_day(after)
	move = after
	_contact("draw", 8)
	_check(request.personnel_ids().size() == 2, "二战英雄单独出战")
	var two := _submit()
	_check(two.valid and History.tally(two.report.player).enrolled == 0 and History.tally(two.report.enemy).enrolled == 0, "仅两名英雄跨日仍不补兵")
	print("S04_MIXED deployed=299 dead=147/150 second=2")


func _invalid_cases() -> void:
	var before := FileAccess.get_file_as_string(path)
	for kind in ["cancelled", "wrong_id", "unknown", "missing", "both_missing", "substitute", "duplicate",
			"state", "hero", "hero_faction", "hero_state", "stale", "unpaid", "no_hp", "wrong_hp",
			"missing_hp", "zero_hp", "negative_hp", "fallen_alive", "hero_hp", "infinite_hp", "stale_hp"]:
		_new("player_victory")
		var member := result.surviving_ids[1]
		match kind:
			"cancelled": result.outcome = "cancelled"
			"wrong_id": result.battle_id = "wrong"
			"unknown": result.outcome = "other"
			"missing": result.surviving_ids.erase(member)
			"both_missing", "substitute":
				result.original_personnel_ids.erase(member)
				result.surviving_ids.erase(member)
				if kind == "substitute":
					result.surviving_ids.append("stranger")
					result.original_personnel_ids.append("stranger")
				result.build_final_states()
			"duplicate": result.fallen_ids.append(member)
			"state": result.final_states[member] = "fallen"
			"hero": result.hero_states.clear()
			"hero_faction": result.hero_states[move.army.roster.hero.hero_id].faction_id = "enemy"
			"hero_state": result.hero_states[move.opponent.roster.hero.hero_id].state = "fallen"
			"stale": move.opponent.cell += Vector2i.UP
			"unpaid": point.charged = false
			"no_hp": result.statistics.clear()
			"wrong_hp": result.statistics.campaign_health[member] = 101
			"missing_hp": result.statistics.campaign_health.erase(member)
			"zero_hp": result.statistics.campaign_health[member] = 0
			"negative_hp": result.statistics.campaign_health[member] = -1
			"fallen_alive":
				_down(member)
				result.statistics.campaign_health[member] = 1
				result.build_final_states()
			"hero_hp": result.hero_states[move.army.roster.hero.hero_id].health = 300.0
			"infinite_hp": result.statistics.campaign_health[member] = INF
			"stale_hp": move.army.health[member] = 49.0
		var raw := result.to_dict()
		_check(_submit().status == "invalid" and _submit().status == "invalid", "异常拒绝 " + kind)
		_check(result.to_dict() == raw and move.history.count() == 0 and move.army.ap == 14 and move.army.cell == CONTACT, "拒绝保持原状 " + kind)
	_check(before == FileAccess.get_file_as_string(path), "异常无写入")


func _movement_cases() -> void:
	_new("enemy_victory")
	var defeat := _submit()
	var after: StrategyMovementSystem = defeat.movement
	_check(after.army.cell == Vector2i(12, 10) and after.army.ap == 0 and after.opponent.cell == ENEMY, "沿来路后退，今日行动结束")
	_check(after.army.ready_count() == 24 and not after.army.disbanded, "仅战败不解散")
	_new("enemy_victory", CONTACT, [Vector2i(12, 10)])
	after = _submit().movement
	_check(after.army.cell == Vector2i(13, 11) and after.army.ap == 0, "原地接敌绕过岩壁撤向最近安全格")
	_new("enemy_victory", CONTACT, [Vector2i(12, 10), Vector2i(13, 9), Vector2i(13, 11)])
	after = _submit().movement
	_check(after.army.trapped and after.army.cell == CONTACT and after.army.ready_count() == 24, "无处可退保留受困军团")
	_new("player_victory", CONTACT, [Vector2i(15, 10), Vector2i(14, 9), Vector2i(14, 11)])
	after = _submit().movement
	_check(after.opponent.trapped and after.army.cell == CONTACT and after.opponent.cell == ENEMY, "受困残军不消失、不重叠")
	_new("draw")
	after = _submit().movement
	_check(after.army.ap == 14 and after.army.cell == CONTACT and after.opponent.cell == ENEMY and not after.preview_encounter(), "平局当天禁止重打")
	after = save.load_game(save.AFTER_BATTLE).movement
	_check(not after.preview_encounter() and after.preview(Vector2i(12,10)), "读档不解除平局限制，允许行军")
	StrategyTurnSystem.new().end_day(after)
	_check(after.preview_encounter(), "次日可再战")


func _disband_cases() -> void:
	for outcome in ["player_victory", "enemy_victory", "draw"]:
		for who in ["player", "enemy", "both"]:
			_new(outcome)
			_down(move.army.roster.units[0].unit_id)
			if who != "enemy":
				_down(move.army.roster.hero.hero_id)
			if who != "player":
				_down(move.opponent.roster.hero.hero_id)
			result.build_final_states()
			var res := _submit()
			_check(res.valid, "英雄阵亡 " + who + " " + outcome + " " + str(res.get("error", "")))
			if not res.valid:
				continue
			var saved := save.load_game(save.AFTER_BATTLE)
			var after: StrategyMovementSystem = saved.movement
			var stats := History.tally(res.report.player)
			_check(stats.dead == 1 and stats.dismissed == (0 if who == "enemy" else 23), "解散者不计入死者")
			_check(after.army.disbanded == (who != "enemy") and (after.opponent == null) == (who != "player"), "解散独立于胜负")
			if after.army.disbanded:
				_check(after.army.ready_count() == 0 and after.army.ap == 0 and not saved.selected and not after.preview(CONTACT), "解散后无行动")
				_check(not StrategyTurnSystem.new().end_day(after) and after.army.battle_roster() == null, "禁止解散军团复活")
			else:
				_check(after.grid.occupied.is_empty() and after.army.ready_count() == 23, "移除敌军占格")
			_check(Settlement.submit(result, null, after, 7, save).status == "duplicate", "解散战报也只提交一次")


func _last_point() -> void:
	move = StrategyMovementSystem.new(Vector2i(40, 24), StrategyArmyData.starting_at(CONTACT))
	move.set_opponent(StrategyArmyData.enemy_at(ENEMY))
	move.army.ap = 1
	_contact("player_victory")
	var hero := move.army.roster.hero.hero_id
	result.surviving_ids.erase(hero)
	result.routed_ids.append(hero)
	result.hero_states[hero].state = "routed"
	result.build_final_states()
	var decision := _submit()
	_check(decision.valid and decision.report.player.hero_state == "routed", "英雄溃逃单列")
	var after: StrategyMovementSystem = save.load_game(save.AFTER_BATTLE).movement
	_check(after.army.cell == ENEMY and after.army.ap == 0 and not after.army.disbanded, "最后一点获胜前进不透支")
	_check(after.preview(CONTACT) and not after.confirm() and after.army.cell == ENEMY, "零点不得免费行军")
	print("S04_LIMIT ap=1>0 hero=routed")


func _interruption() -> void:
	_new("player_victory")
	for i in 3:
		_down(move.army.roster.units[i].unit_id)
	result.build_final_states()
	var before := FileAccess.get_file_as_string(path)
	var failed := Settlement.submit(result, point, move, point.day, InterruptedSave.new(save.path))
	_check(failed.status == "write_failed" and FileAccess.get_file_as_string(path) == before \
		and not FileAccess.file_exists(path + ".tmp"), "替换中断保留旧档")
	_check(move.army.cell == CONTACT and move.army.ap == 14 and move.army.ready_count() == 24 and move.history.count() == 0, "中断无半笔战损")
	var retry := _submit()
	_check(retry.valid and retry.movement.army.ready_count() == 21 and retry.movement.army.ap == 14, "重试只扣一次")


func _corrupt_archives() -> void:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for kind in ["checksum", "duplicate", "hero", "foreign", "missing", "missing_hp", "wrong_hp", "wrong_type",
			"extra_ap", "bonus", "moved", "wrong_army", "wrong_day", "lower_ap", "enemy_ap", "absent_enemy", "wrong_enemy"]:
		var bad := raw.duplicate(true)
		match kind:
			"checksum": bad.battle_history.reports[0].day = 1
			"duplicate":
				bad.battle_history.reports.append(bad.battle_history.reports[0])
				bad.battle_history.checksum = JSON.stringify(bad.battle_history.reports).sha256_text()
			"hero": bad.health[bad.hero_id] = 0
			"foreign": bad.health["stranger"] = 5
			"missing": bad.units.pop_back()
			"missing_hp": bad.health.erase(bad.units[0].unit_id)
			"wrong_hp": bad.health[bad.units[0].unit_id] = 1.5
			"wrong_type": bad.units[0].unit_type_id = "elite"
			"extra_ap": bad.ap = 24
			"bonus": bad.leadership_bonus = 7
			"moved": bad.cell = [13, 10]
			"wrong_army": bad.army_id = "other"
			"wrong_day": bad.day += 1
			"lower_ap": bad.ap -= 1
			"enemy_ap": bad.enemy.ap -= 1
			"absent_enemy": bad.enemy = null
			"wrong_enemy": bad.enemy.army_id = "other"
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(bad))
		file.close()
		_check(save.load_game(save.AFTER_BATTLE).is_empty(), "拒绝不一致档 " + kind)
