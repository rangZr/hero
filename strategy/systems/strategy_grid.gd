class_name StrategyGrid
extends RefCounted

## 静态地形只在建图或读档时创建。四个方向的顺序固定，等长路径也可复现。
const DIRECTIONS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
const NONE := Vector2i(-1, -1)

var bounds: Rect2i
var blocked: Dictionary[Vector2i, bool] = {}
## 只登记本次寻路者以外的军团。动态占格不属于岩壁，不写入 blocked_cells。
var occupied: Dictionary[Vector2i, bool] = {}


func _init(size: Vector2i, obstacles: Array[Vector2i] = [], occupied_cells: Array[Vector2i] = []) -> void:
	bounds = Rect2i(Vector2i.ZERO, size)
	for cell in obstacles:
		if bounds.has_point(cell):
			blocked[cell] = true
	blocked.make_read_only()
	for cell in occupied_cells:
		occupied[cell] = true
	occupied.make_read_only()


func walkable(cell: Vector2i) -> bool:
	return bounds.has_point(cell) and not blocked.has(cell) and not occupied.has(cell)


func shortest_path(origin: Vector2i, target: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if origin == target or not walkable(origin) or not walkable(target):
		return path
	# 优先保留旧版先横后纵的路线。走得通时已达理论最短距离，无需遍历整张地图。
	var point := origin
	while point != target:
		if point.x != target.x:
			point.x += signi(target.x - point.x)
		else:
			point.y += signi(target.y - point.y)
		if not walkable(point):
			break
		path.append(point)
	if point == target:
		return path
	path.clear()
	var parents := _search(origin, target, -1)
	if not parents.has(target):
		return path
	var cell := target
	while cell != origin:
		path.append(cell)
		cell = parents[cell]
	path.reverse()
	return path


func reachable(origin: Vector2i, steps: int) -> Dictionary[Vector2i, Vector2i]:
	return _search(origin, NONE, maxi(steps, 0))


## 每步等价，逐层广度优先搜索。预算为 -1 时，找到目标或遍历完连通区域即停。
func _search(origin: Vector2i, target: Vector2i, budget: int) -> Dictionary[Vector2i, Vector2i]:
	var parents: Dictionary[Vector2i, Vector2i] = {}
	if not walkable(origin):
		return parents
	parents[origin] = origin
	var queue: Array[Vector2i] = [origin]
	var head := 0
	var depth := 0
	while head < queue.size() and (budget < 0 or depth < budget):
		var layer_end := queue.size()
		while head < layer_end:
			var point := queue[head]
			head += 1
			for direction in DIRECTIONS:
				var next := point + direction
				if parents.has(next) or not walkable(next):
					continue
				parents[next] = point
				if next == target:
					return parents
				queue.append(next)
		depth += 1
	return parents
