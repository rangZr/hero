class_name StrategyEncounterSystem
extends RefCounted

## 一次主动接近的记录。只存稳定编号和格子，不持有场景节点或战场对象。
## 相同距离时按敌军的左、右、上、下选接触格。
const CONTACT_ORDER: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
const BATTLE_COST := 1

var attacker_id: String
var defender_id: String
var origin: Vector2i
var origin_ap: int
var target_cell: Vector2i
var contact_cell: Vector2i
var previous_cell: Vector2i


static func hostile(first: StrategyArmyData, second: StrategyArmyData) -> bool:
	if first == null or second == null or first.disbanded or second.disbanded or first.roster == null or second.roster == null:
		return false
	var a := first.roster
	var b := second.roster
	return a.hero != null and b.hero != null and a.army_id != b.army_id \
		and not a.faction_id.is_empty() and not b.faction_id.is_empty() and a.faction_id != b.faction_id


static func adjacent(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) == 1


## 参数按发起方、目标方排列。反向发起时传入对应行动方的占格视图。
static func plan(grid: StrategyGrid, attacker: StrategyArmyData,
		defender: StrategyArmyData) -> StrategyEncounterSystem:
	if not hostile(attacker, defender) or not grid.walkable(attacker.cell) \
			or not grid.occupied.has(defender.cell):
		return null
	var contact := nearest_contact(grid, attacker.cell, defender.cell)
	if contact == StrategyGrid.NONE:
		return null
	var order := StrategyEncounterSystem.new()
	order.attacker_id = attacker.roster.army_id
	order.defender_id = defender.roster.army_id
	order.origin = attacker.cell
	order.origin_ap = attacker.ap
	order.previous_cell = attacker.cell
	order.target_cell = defender.cell
	order.contact_cell = contact
	return order


static func nearest_contact(grid: StrategyGrid, start: Vector2i, target: Vector2i) -> Vector2i:
	if adjacent(start, target):
		return start
	var best := StrategyGrid.NONE
	var shortest := grid.bounds.get_area() + 1
	for offset in CONTACT_ORDER:
		var cell := target + offset
		# 曼哈顿距离只是下界，实际开销仍按绕行路径核算。
		if not grid.walkable(cell) or absi(cell.x - start.x) + absi(cell.y - start.y) >= shortest:
			continue
		var steps := grid.shortest_path(start, cell).size()
		if steps > 0 and steps < shortest:
			best = cell
			shortest = steps
	return best


func valid_target(attacker: StrategyArmyData, defender: StrategyArmyData) -> bool:
	return hostile(attacker, defender) and attacker.roster.army_id == attacker_id \
		and defender.roster.army_id == defender_id and defender.cell == target_cell


func can_contact(attacker: StrategyArmyData, defender: StrategyArmyData) -> bool:
	return valid_target(attacker, defender) and attacker.cell == contact_cell \
		and adjacent(attacker.cell, defender.cell)
