class_name StrategyArmyData
extends RefCounted

## 地图持有独立名单。24 是新局的样例兵数，容量由英雄和兵种配置决定。
const DAILY_AP := 24
const DAILY_HEAL_RATIO := 0.20
const DISPLAY_NAME := "皇家军团"

var roster: BattleArmyData
var cell: Vector2i
var ap: int = DAILY_AP
## 只记录未满的生命。存档和会战交接时导出全名单，遗漏、串号或越界均不能入场。
var health: Dictionary[String, float] = {}
var disbanded := false
var trapped := false


func duplicate_data() -> StrategyArmyData:
	var copy := StrategyArmyData.new()
	copy.roster = roster.duplicate_data()
	copy.cell = cell
	copy.ap = ap
	copy.health = health.duplicate()
	copy.disbanded = disbanded
	copy.trapped = trapped
	return copy


func same_personnel(other: StrategyArmyData) -> bool:
	return roster.to_dict() == other.roster.to_dict() and health == other.health \
		and disbanded == other.disbanded and trapped == other.trapped


func ready_count() -> int:
	return roster.soldier_count()


func battle_roster() -> BattleArmyData:
	return null if disbanded else roster.duplicate_data()


func health_limits() -> Dictionary:
	var limits := {}
	if not disbanded:
		limits[roster.hero.hero_id] = BattleUnitData.HERO_MAX_HEALTH
		for unit in roster.units:
			limits[unit.unit_id] = unit.max_health
	return limits


func health_snapshot() -> Dictionary:
	var values := health_limits()
	for id in health:
		values[id] = health[id]
	return values


func hero_hp() -> float:
	return 0.0 if disbanded else health.get(roster.hero.hero_id, BattleUnitData.HERO_MAX_HEALTH)


func soldiers_hp() -> Vector2:
	var total := Vector2.ZERO
	for unit in roster.units:
		total += Vector2(health.get(unit.unit_id, unit.max_health), unit.max_health)
	return total


static func hp_text(hp: float, maximum: float) -> String:
	return "%s / %s" % [life_number(hp), life_number(maximum)]


static func life_number(value: float) -> String:
	if value > 0 and value < 0.01:
		return "<0.01"
	return String.num(value, 2).trim_suffix(".0")


static func health_after(hp: float, maximum: float, days: int = 1) -> float:
	return minf(maximum, hp + days * maximum * DAILY_HEAL_RATIO)


static func valid_hp(value: Variant, maximum: float) -> bool:
	return (value is int or value is float) and is_finite(value) and value > 0.0 and value <= maximum


func restore_health(values: Variant) -> bool:
	var limits := health_limits()
	if not values is Dictionary or values.size() != limits.size():
		return false
	var current: Dictionary[String, float] = {}
	for id in limits:
		if not valid_hp(values.get(id), limits[id]):
			return false
		if values[id] < limits[id]:
			current[id] = float(values[id])
	health = current
	return true


func recover_day() -> void:
	if disbanded:
		return
	ap = DAILY_AP
	var limits := health_limits()
	for id in health.keys():
		var maximum: float = limits[id]
		var value := health_after(health[id], maximum)
		if value >= maximum:
			health.erase(id)
		else:
			health[id] = value


## 唯一玩家军团解散后仅保留编号与最后位置供存读档及复查，地图不再生成棋子。
func disband() -> void:
	disbanded = true
	ap = 0
	trapped = false
	health.clear()
	roster.units.clear()


static func starting_at(start: Vector2i) -> StrategyArmyData:
	return _sample(start, "player", "player", "army_player_campaign_001", "hero_campaign_001",
		"王旗骑士", "campaign_soldier_")


static func enemy_at(start: Vector2i) -> StrategyArmyData:
	return _sample(start, "enemy", "enemy_ai", "army_enemy_campaign_001", "hero_enemy_campaign_001",
		"敌方旗将", "enemy_campaign_soldier_")


static func _sample(start: Vector2i, faction: String, mode: String, army_id: String,
		hero_id: String, hero_name: String, prefix: String) -> StrategyArmyData:
	var army := StrategyArmyData.new()
	army.cell = start
	var hero := BattleHeroData.new(hero_id, hero_name, faction)
	army.roster = BattleArmyData.new(army_id, faction, mode, hero)
	for index in range(1, 25):
		army.roster.units.append(BattleUnitData.new(prefix + "%04d" % index, "militia", faction))
	return army


## 先核对各军内部名单，再检查跨军重号。英雄和普通士兵共用人员编号空间。
func distinct_from(other: StrategyArmyData) -> bool:
	if not valid_roster() or other == null or not other.valid_roster() or roster.army_id == other.roster.army_id:
		return false
	var ids := {roster.hero.hero_id: true}
	for unit in roster.units:
		ids[unit.unit_id] = true
	if ids.has(other.roster.hero.hero_id):
		return false
	for unit in other.roster.units:
		if ids.has(unit.unit_id):
			return false
	return true


func valid_roster() -> bool:
	if roster == null or roster.hero == null or roster.army_id.strip_edges().is_empty():
		return false
	var hero := roster.hero
	if hero.hero_id.strip_edges().is_empty() or hero.faction_id != roster.faction_id:
		return false
	var ids := {hero.hero_id: true}
	for unit in roster.units:
		if unit == null or unit.is_hero or unit.faction_id != roster.faction_id:
			return false
		if unit.unit_id.strip_edges().is_empty() or ids.has(unit.unit_id) or unit.leadership_cost() < 0:
			return false
		ids[unit.unit_id] = true
	if disbanded and (ap != 0 or trapped or not roster.units.is_empty()):
		return false
	var limits := health_limits()
	for id in health:
		if not limits.has(id) or not valid_hp(health[id], limits[id]):
			return false
	return roster.leadership_used() <= hero.effective_leadership()
