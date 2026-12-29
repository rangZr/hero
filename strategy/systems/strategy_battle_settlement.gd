class_name StrategyBattleSettlement
extends RefCounted

## 只处理已有战果。所有裁定先在独立地图上完成，通过战后档回读与替换后再交给场景。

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
	if not _valid_health(verified, checkpoint):
		return _error("invalid", "参战人员生命、阵营或战场状态不符")
	var next := checkpoint.restore_movement()
	var report := {
		"battle_id": verified.battle_id, "fingerprint": fingerprint,
		"day": day, "outcome": verified.outcome, "rules": 5, "attacker_id": checkpoint.attacker.roster.army_id,
		"player": _resolve_army(next.army, verified),
		"enemy": _resolve_army(next.opponent, verified),
	}
	_place_armies(next, checkpoint.previous_cell, report, checkpoint.defending)
	_record_position(report.player, next.army)
	_record_position(report.enemy, next.opponent)
	if next.opponent.disbanded:
		next.set_opponent(null)
	next.history = move.history.with_report(report)
	if not saves.save_battle(next, day, checkpoint.selected and not next.army.disbanded, checkpoint.center, checkpoint.zoom):
		return _error("write_failed", saves.error)
	checkpoint.remember_report(report)
	return {"status": "accepted", "valid": true, "report": report, "movement": next}


static func _error(status: String, reason: String) -> Dictionary:
	return {"status": status, "valid": false, "error": reason}


static func _valid_health(result: BattleResult, checkpoint: StrategyBattleAdapter) -> bool:
	var values: Variant = result.statistics.get("campaign_health")
	if not values is Dictionary or values.size() != result.final_states.size() or result.hero_states.size() != 2:
		return false
	for army: StrategyArmyData in [checkpoint.player, checkpoint.enemy]:
		var hero := army.roster.hero.hero_id
		var status: Variant = result.hero_states.get(hero)
		if not status is Dictionary or status.get("faction_id") != army.roster.faction_id \
				or status.get("state") != StrategyBattleHistory.HERO_STATES[result.final_states[hero]] \
				or status.get("health") != values.get(hero) or status.get("max_health") != BattleUnitData.HERO_MAX_HEALTH:
			return false
		var limits := army.health_limits()
		for id in limits:
			var hp: Variant = values.get(id)
			if result.final_states[id] == "fallen":
				if not (hp is int or hp is float) or hp != 0:
					return false
			elif not StrategyArmyData.valid_hp(hp, limits[id]):
				return false
	return true


static func _resolve_army(army: StrategyArmyData, result: BattleResult) -> Dictionary:
	var roster := army.roster
	var hero := roster.hero
	var before := army.health_snapshot()
	var hp: Dictionary = result.statistics.campaign_health
	var hero_state: String = result.hero_states[hero.hero_id].state
	var lost := hero_state == "fallen"
	var retained: Array[BattleUnitData] = []
	var people: Array[Dictionary] = []
	var living := {hero.hero_id: hp[hero.hero_id]}
	for unit in roster.units:
		var id := unit.unit_id
		var state: String = result.final_states[id]
		var fate := "dead" if state == "fallen" else ("dismissed" if lost else "ready")
		if fate == "ready":
			retained.append(unit)
			living[id] = hp[id]
		people.append({"id": id, "type": unit.unit_type_id, "state": state, "fate": fate,
			"hp": hp[id], "start_hp": before[id]})
	if lost:
		army.disband()
	else:
		roster.units = retained
		army.restore_health(living)
	return {
		"army_id": roster.army_id, "hero_id": hero.hero_id, "hero_name": hero.display_name,
		"hero_state": hero_state, "hero_hp": hp[hero.hero_id], "hero_start_hp": before[hero.hero_id],
		"capacity": hero.effective_leadership(), "people": people,
		"before": [army.cell.x, army.cell.y], "action": "disband" if lost else "hold",
	}


static func _record_position(side: Dictionary, army: StrategyArmyData) -> void:
	side.after = [army.cell.x, army.cell.y]
	side.ap = army.ap


## 进攻方胜利才进占。双方英雄生死独立于原战场判定的胜负。
static func _place_armies(move: StrategyMovementSystem, previous: Vector2i, report: Dictionary, defending: bool) -> void:
	if report.outcome == "draw":
		if not move.army.disbanded and not move.opponent.disbanded:
			move.draw_opponent = move.opponent.roster.army_id
		for side: Dictionary in [report.player, report.enemy]:
			if side.action != "disband":
				side.action = "draw"
		return
	var won: bool = report.outcome == "player_victory"
	var winner := move.army if won else move.opponent
	var loser := move.opponent if won else move.army
	var winning: Dictionary = report.player if won else report.enemy
	var losing: Dictionary = report.enemy if won else report.player
	var target := loser.cell
	var attack_won := won != defending
	if not loser.disbanded:
		var grid := StrategyGrid.new(move.bounds.size, move.grid.blocked.keys(), [winner.cell])
		var retreat := _retreat_cell(grid, target, winner.cell, StrategyGrid.NONE if attack_won else previous)
		loser.ap = 0
		loser.trapped = retreat == StrategyGrid.NONE
		if loser.trapped:
			losing.action = "trapped"
			return
		loser.cell = retreat
		losing.action = "retreat"
	if attack_won and not winner.disbanded:
		winner.cell = target
		winner.trapped = false
		winning.action = "advance"
	move.revalidate()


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
