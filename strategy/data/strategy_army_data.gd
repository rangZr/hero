class_name StrategyArmyData
extends RefCounted

## 地图持有独立名单。24 是新局的样例兵数，容量由英雄和兵种配置决定。
const DAILY_AP := 24
const DISPLAY_NAME := "皇家军团"

var roster: BattleArmyData
var cell: Vector2i
var ap: int = DAILY_AP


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
	return roster.leadership_used() <= hero.effective_leadership()
