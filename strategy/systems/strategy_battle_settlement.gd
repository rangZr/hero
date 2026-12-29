class_name StrategyBattleSettlement
extends RefCounted

## S04 只处理已有战果。所有裁定先在独立地图上完成，通过战后档回读与替换后再交给场景。
const FATAL_SHARE := 0.4


static func submit(result: BattleResult, checkpoint: StrategyBattleAdapter, move: StrategyMovementSystem,
		day: int, saves: StrategySaveSystem) -> Dictionary:
	if result == null or move == null or result.outcome not in StrategyBattleHistory.OUTCOMES:
		return _error("invalid", "缺少正式战果")
	# 原登记器会重建 final_states。只校验副本，不能让一次失败的校验改变下次提交。
	var checked := BattleResultLedger.new().submit(result.duplicate_data())
	if not checked.valid:
		return _error("invalid", checked.errors[0])
	var verified: BattleResult = checked.result
	var fingerprint := JSON.stringify(verified.to_dict(), "", true, true).sha256_text()
	var saved := move.history.get_report(verified.battle_id)
	if saved.is_empty() and checkpoint != null:
		saved = checkpoint.receipt(verified.battle_id)
	if not saved.is_empty():
		if saved.fingerprint != fingerprint:
			return _error("conflict", "同一会战编号已登记不同战果")
		return {"status": "duplicate", "valid": true, "report": saved}
	if checkpoint == null or not checkpoint.matches_map(move, day) or not checkpoint.matches_result(verified):
		return _error("invalid", "会战编号、接敌位置或原始参战名单不符")
	if verified.hero_states.size() != 2 or not _valid_hero(verified, checkpoint.attacker) \
			or not _valid_hero(verified, checkpoint.defender):
		return _error("invalid", "英雄编号、阵营或战场状态不符")
	var next := checkpoint.restore_movement()
	var report := {
		"battle_id": verified.battle_id, "fingerprint": fingerprint,
		"day": day, "outcome": verified.outcome,
		"player": _resolve_army(next.army, verified),
		"enemy": _resolve_army(next.opponent, verified),
	}
	_place_armies(next, checkpoint.previous_cell, report)
	_record_position(report.player, next.army)
	_record_position(report.enemy, next.opponent)
	next.history = move.history.with_report(report)
	if not saves.save_battle(next, day, checkpoint.selected, checkpoint.center, checkpoint.zoom):
		return _error("write_failed", saves.error)
	checkpoint.remember_report(report)
	return {"status": "accepted", "valid": true, "report": report, "movement": next}


static func _error(status: String, reason: String) -> Dictionary:
	return {"status": status, "valid": false, "error": reason}


static func _valid_hero(result: BattleResult, army: StrategyArmyData) -> bool:
	var id := army.roster.hero.hero_id
	var status: Variant = result.hero_states.get(id)
	return status is Dictionary and status.get("faction_id") == army.roster.faction_id \
		and status.get("state") == StrategyBattleHistory.HERO_STATES[result.final_states[id]]


## 按军团分别四舍五入。以会战号和人员编号作稳定排序，不依赖名单顺序或全局随机数。
static func _fatalities(army: StrategyArmyData, result: BattleResult) -> Dictionary:
	var ranked: Array[Dictionary] = []
	for unit in army.roster.units:
		var id := unit.unit_id
		if result.final_states.get(id) == "fallen":
			ranked.append({"id": id, "key": (result.battle_id + "/" + id).sha256_text()})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.key < b.key)
	var dead := {}
	for i in roundi(ranked.size() * FATAL_SHARE):
		dead[ranked[i].id] = true
	return dead


static func _resolve_army(army: StrategyArmyData, result: BattleResult) -> Dictionary:
	var roster := army.roster
	var hero := roster.hero
	var hero_state: String = result.hero_states[hero.hero_id].state
	army.hero_rest_days = StrategyBattleHistory.HERO_REST_DAYS if hero_state == "fallen" else 0
	var dead := _fatalities(army, result)
	var retained: Array[BattleUnitData] = []
	var people: Array[Dictionary] = []
	for unit in roster.units:
		var id := unit.unit_id
		var state: String = "reserve" if army.wounded.has(id) else result.final_states[id]
		var fate := "ready"
		if dead.has(id):
			fate = "dead"
		else:
			retained.append(unit)
			if state in ["reserve", "fallen"]:
				army.wounded[id] = true
				fate = "wounded"
		people.append({"id": id, "type": unit.unit_type_id, "state": state, "fate": fate})
	roster.units = retained
	return {
		"army_id": roster.army_id, "hero_id": hero.hero_id, "hero_name": hero.display_name,
		"hero_state": hero_state, "capacity": hero.effective_leadership(), "people": people,
		"before": [army.cell.x, army.cell.y], "action": "hold",
	}


static func _record_position(side: Dictionary, army: StrategyArmyData) -> void:
	side.after = [army.cell.x, army.cell.y]
	side.ap = army.ap


static func _place_armies(move: StrategyMovementSystem, previous: Vector2i, report: Dictionary) -> void:
	var player := move.army
	var enemy := move.opponent
	match report.outcome:
		"player_victory":
			var target := enemy.cell
			var retreat := _retreat_cell(move.grid, enemy.cell, player.cell, StrategyGrid.NONE)
			if retreat == StrategyGrid.NONE:
				# 封闭死角保留残军和占格，胜方不与其重叠。
				enemy.trapped = true
				report.enemy.action = "trapped"
			else:
				enemy.cell = retreat
				enemy.trapped = false
				move.revalidate()
				player.cell = target
				player.trapped = false
				report.player.action = "advance"
				report.enemy.action = "retreat"
		"enemy_victory":
			var retreat := _retreat_cell(move.grid, player.cell, enemy.cell, previous)
			player.ap = 0
			player.trapped = retreat == StrategyGrid.NONE
			if not player.trapped:
				player.cell = retreat
			report.player.action = "trapped" if player.trapped else "retreat"
		"draw":
			move.draw_opponent = enemy.roster.army_id
			report.player.action = "draw"
			report.enemy.action = "draw"


## 当前地图只有两军。优先沿来路退一格，再按远离胜方、固定四邻顺序择空格。
## 相邻格全封闭时没有可通行的第一步，禁止穿越胜方或岩壁。
static func _retreat_cell(grid: StrategyGrid, origin: Vector2i, winner: Vector2i, previous: Vector2i) -> Vector2i:
	var options := [previous, origin + (origin - winner)]
	for direction in StrategyGrid.DIRECTIONS:
		options.append(origin + direction)
	for cell in options:
		if cell != winner and StrategyEncounterSystem.adjacent(origin, cell) and grid.walkable(cell):
			return cell
	return StrategyGrid.NONE
