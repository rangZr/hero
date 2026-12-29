class_name StrategyEnemyAI
extends RefCounted

## 一个敌方日行动。复用军团的预览、逐格扣费、占格、障碍与接敌规则。
## 兵力评分只用于决定地图意图，不推算战斗胜负。
const CAUTION_RATIO := 0.8
const HERO_WEIGHT := 5.0
const SAFE_DISTANCE := 10
const WITHDRAW_STEPS := 6
const STEP_SECONDS := 0.08

var march: StrategyMovementSystem
var intent := "hold"
var notice := ""
var _finished := false


static func strength(army: StrategyArmyData) -> float:
	if army == null or army.disbanded:
		return 0.0
	var score := HERO_WEIGHT * army.hero_hp() / BattleUnitData.HERO_MAX_HEALTH
	for unit in army.roster.units:
		score += unit.leadership_cost() * float(army.health.get(unit.unit_id, unit.max_health)) / unit.max_health
	return score


static func plan(move: StrategyMovementSystem) -> StrategyEnemyAI:
	if move.opponent == null or move.opponent.ap < 1 or not move.encounter_blocker().is_empty() \
			or move.state in [StrategyMovementSystem.State.CONTACT, StrategyMovementSystem.State.MARCHING]:
		return null
	var ai := StrategyEnemyAI.new()
	ai.march = StrategyMovementSystem.new(move.bounds.size, move.opponent, STEP_SECONDS, move.grid.blocked.keys())
	if not ai.march.set_opponent(move.army):
		return null
	if strength(move.opponent) < strength(move.army) * CAUTION_RATIO:
		var target := ai._safe_cell()
		if target != move.opponent.cell and ai.march.preview(target) and ai.march.confirm():
			ai.intent = "withdraw"
			ai.notice = "敌军撤离，拉开距离"
		else:
			ai.notice = "敌军兵力不足，原地休整"
	elif ai.march.preview_encounter() and ai.march.confirm():
		ai.intent = "pursue"
		ai.notice = "敌军正在接近"
	else:
		ai.notice = "敌军无路可达，原地待命"
	return ai


## 每回合向更远的合法格撤离，达到安全距离即停。等距取四向广搜先到达的格子。
func _safe_cell() -> Vector2i:
	var best := march.army.cell
	var threat := march.opponent.cell
	var distance := _distance(best, threat)
	if distance >= SAFE_DISTANCE:
		return best
	var options := march.grid.reachable(best, mini(WITHDRAW_STEPS, march.reachable_steps()))
	for cell in options:
		var gap := _distance(cell, threat)
		if gap > distance:
			distance = gap
			best = cell
			if distance >= SAFE_DISTANCE:
				break
	return best


static func _distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func advance(move: StrategyMovementSystem, delta: float) -> bool:
	if _finished:
		return true
	if move.opponent != march.army or move.army != march.opponent or not move.encounter_blocker().is_empty():
		_finished = true
		notice = "敌军目标已变化"
		return true
	march.advance(delta)
	move.revalidate()
	if march.state == StrategyMovementSystem.State.MARCHING:
		return false
	_finished = true
	if march.state == StrategyMovementSystem.State.CONTACT and move.receive_attack(march.encounter):
		notice = "敌军来袭，我军防守不消耗行动力"
	elif intent == "pursue":
		notice = "敌军接近，今日行动结束"
	return true
