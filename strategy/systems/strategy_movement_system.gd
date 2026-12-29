class_name StrategyMovementSystem
extends RefCounted

## 路线不含起点。军团数据只记已落地的整格，插值进度始终可丢弃。
signal contact_reached(order: StrategyEncounterSystem)

enum State { IDLE, PREVIEW, MARCHING, PAUSED, CONTACT }
const STEP_COST := 1
const NO_CELL := StrategyGrid.NONE

var grid: StrategyGrid
var bounds: Rect2i:
	get: return grid.bounds
var army: StrategyArmyData
var opponent: StrategyArmyData
var encounter: StrategyEncounterSystem
var history := StrategyBattleHistory.new()
var draw_opponent := ""
var route: Array[Vector2i] = []
var state := State.IDLE
var fraction := 0.0
var seconds_per_step: float


func _init(size: Vector2i, data: StrategyArmyData, duration: float = 0.18,
		obstacles: Array[Vector2i] = []) -> void:
	grid = StrategyGrid.new(size, obstacles)
	army = data
	seconds_per_step = maxf(0.01, duration)


func set_opponent(other: StrategyArmyData) -> bool:
	if other != null and (not bounds.has_point(other.cell) or grid.blocked.has(other.cell) or other.disbanded \
			or (not army.disbanded and other.cell == army.cell) or not army.distinct_from(other)):
		return false
	opponent = other
	revalidate()
	return true


## 暂停和预览期间目标也可能失效。占格改变时替换网格，同时使可达范围缓存失效。
func revalidate() -> bool:
	var invalid := encounter != null and not valid_encounter()
	var changed := not grid.occupied.is_empty() if opponent == null else not grid.occupied.has(opponent.cell)
	if changed:
		var cells: Array[Vector2i] = []
		if opponent != null:
			cells.append(opponent.cell)
			invalid = invalid or route.has(opponent.cell)
		grid = StrategyGrid.new(bounds.size, grid.blocked.keys(), cells)
	if invalid:
		cancel()
	return changed or invalid


func encounter_blocker() -> String:
	if army.disbanded:
		return "领军英雄已阵亡，军团已解散"
	if opponent == null or opponent.roster == null:
		return "目标已离开"
	if draw_opponent == opponent.roster.army_id:
		return "今日两军已战平，不能再次交战"
	return ""


func defending() -> bool:
	return encounter != null and encounter.defender_id == army.roster.army_id


func valid_encounter() -> bool:
	if encounter == null or not encounter_blocker().is_empty():
		return false
	if defending():
		return state == State.CONTACT and encounter.can_contact(opponent, army)
	return encounter.valid_target(army, opponent)


func receive_attack(order: StrategyEncounterSystem, announce := true) -> bool:
	if order == null or not encounter_blocker().is_empty() or state == State.CONTACT \
			or opponent.ap < StrategyEncounterSystem.BATTLE_COST or not order.can_contact(opponent, army):
		return false
	cancel()
	encounter = order
	state = State.CONTACT
	if announce:
		contact_reached.emit(encounter)
	return true


func preview_encounter() -> bool:
	if state == State.CONTACT or not encounter_blocker().is_empty():
		return false
	cancel()
	revalidate()
	encounter = StrategyEncounterSystem.plan(grid, army, opponent)
	if encounter == null:
		return false
	route = grid.shortest_path(army.cell, encounter.contact_cell)
	state = State.PREVIEW
	return true


func destination() -> Vector2i:
	if encounter != null:
		return encounter.contact_cell
	return NO_CELL if route.is_empty() else route.back()


func cost() -> int:
	return route.size() * STEP_COST


func reachable_steps() -> int:
	return floori(float(army.ap) / STEP_COST)


func today_end() -> Vector2i:
	var count := mini(reachable_steps(), route.size())
	return route[count - 1] if count > 0 else army.cell


func preview(target: Vector2i) -> bool:
	if army.disbanded or state == State.CONTACT:
		return false
	cancel()
	revalidate()
	route = grid.shortest_path(army.cell, target)
	if route.is_empty():
		return false
	state = State.PREVIEW
	return true


func _valid_step() -> bool:
	return (encounter == null or encounter.valid_target(army, opponent)) \
		and grid.walkable(route[0]) and army.cell.distance_squared_to(route[0]) == 1


func confirm() -> bool:
	revalidate()
	if army.disbanded or state not in [State.PREVIEW, State.PAUSED]:
		return false
	if route.is_empty():
		return _contact()
	if not _valid_step():
		cancel()
		return false
	if army.ap < STEP_COST:
		state = State.PAUSED
		return false
	state = State.MARCHING
	return true


func _contact() -> bool:
	if encounter == null or not encounter.can_contact(army, opponent):
		cancel()
		return false
	fraction = 0.0
	state = State.CONTACT
	contact_reached.emit(encounter)
	return true


func pause() -> void:
	fraction = 0.0
	state = State.PAUSED if encounter != null or not route.is_empty() else State.IDLE


func cancel() -> void:
	encounter = null
	route.clear()
	pause()


func advance(delta: float) -> void:
	revalidate()
	if state != State.MARCHING:
		return
	fraction += maxf(0.0, delta) / seconds_per_step
	while not route.is_empty():
		if not _valid_step():
			cancel()
			return
		if army.ap < STEP_COST:
			pause()
			return
		if fraction < 1.0:
			return
		if encounter != null:
			encounter.previous_cell = army.cell
		army.cell = route.pop_front()
		army.trapped = false
		army.ap -= STEP_COST
		fraction -= 1.0
		if route.is_empty() and encounter != null:
			_contact()
			return
		if route.is_empty() or army.ap < STEP_COST:
			pause()
			return


func visual_cell() -> Vector2:
	var from := Vector2(army.cell)
	if state != State.MARCHING:
		return from
	return from.lerp(Vector2(route[0]), fraction)
