class_name StrategyMovementSystem
extends RefCounted

## 路线不含起点。军团数据只记已落地的整格，插值进度始终可丢弃。
enum State { IDLE, PREVIEW, MARCHING, PAUSED }
const STEP_COST := 1
const NO_CELL := StrategyGrid.NONE

var grid: StrategyGrid
var bounds: Rect2i:
	get: return grid.bounds
var army: StrategyArmyData
var route: Array[Vector2i] = []
var state := State.IDLE
var fraction := 0.0
var seconds_per_step: float


func _init(size: Vector2i, data: StrategyArmyData, duration: float = 0.18,
		obstacles: Array[Vector2i] = []) -> void:
	grid = StrategyGrid.new(size, obstacles)
	army = data
	seconds_per_step = maxf(0.01, duration)


func destination() -> Vector2i:
	return NO_CELL if route.is_empty() else route.back()


func cost() -> int:
	return route.size() * STEP_COST


func reachable_steps() -> int:
	return floori(float(army.ap) / STEP_COST)


func today_end() -> Vector2i:
	var count := mini(reachable_steps(), route.size())
	return route[count - 1] if count > 0 else army.cell


func preview(target: Vector2i) -> bool:
	cancel()
	route = grid.shortest_path(army.cell, target)
	if route.is_empty():
		return false
	state = State.PREVIEW
	return true


func _valid_step() -> bool:
	return grid.walkable(route[0]) and army.cell.distance_squared_to(route[0]) == 1


func confirm() -> bool:
	if state not in [State.PREVIEW, State.PAUSED] or route.is_empty():
		return false
	if not _valid_step():
		cancel()
		return false
	if army.ap < STEP_COST:
		state = State.PAUSED
		return false
	state = State.MARCHING
	return true


func pause() -> void:
	fraction = 0.0
	state = State.PAUSED if not route.is_empty() else State.IDLE


func cancel() -> void:
	route.clear()
	pause()


func advance(delta: float) -> void:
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
		army.cell = route.pop_front()
		army.ap -= STEP_COST
		fraction -= 1.0
		if route.is_empty() or army.ap < STEP_COST:
			pause()
			return


func visual_cell() -> Vector2:
	var from := Vector2(army.cell)
	if state != State.MARCHING:
		return from
	return from.lerp(Vector2(route[0]), fraction)
