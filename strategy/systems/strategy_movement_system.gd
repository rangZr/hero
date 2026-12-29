class_name StrategyMovementSystem
extends RefCounted

## 路线不含起点。军团数据只记已落地的整格，插值进度始终可丢弃。
enum State { IDLE, PREVIEW, MARCHING, PAUSED }
const STEP_COST := 1
const NO_CELL := Vector2i(-1, -1)

var bounds: Rect2i
var army: StrategyArmyData
var route: Array[Vector2i] = []
var state := State.IDLE
var fraction := 0.0
var seconds_per_step: float


func _init(size: Vector2i, data: StrategyArmyData, duration: float = 0.18) -> void:
	bounds = Rect2i(Vector2i.ZERO, size)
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
	if not bounds.has_point(target) or target == army.cell:
		return false
	# 均一空地上先横后纵即为四向最短路，任意中间格重建后路径一致。
	var point := army.cell
	while point != target:
		if point.x != target.x:
			point.x += signi(target.x - point.x)
		else:
			point.y += signi(target.y - point.y)
		route.append(point)
	state = State.PREVIEW
	return true


func confirm() -> bool:
	if state not in [State.PREVIEW, State.PAUSED] or route.is_empty():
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
	while fraction >= 1.0 and not route.is_empty():
		if army.ap < STEP_COST:
			pause()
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
