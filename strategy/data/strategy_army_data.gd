class_name StrategyArmyData
extends RefCounted

## 地图持有独立名单。24 是新局的样例兵数，容量由英雄和兵种配置决定。
const DAILY_AP := 24
const DISPLAY_NAME := "皇家军团"

var roster: BattleArmyData
var cell: Vector2i
var ap: int = DAILY_AP


static func starting_at(start: Vector2i) -> StrategyArmyData:
	var army := StrategyArmyData.new()
	army.cell = start
	var hero := BattleHeroData.new("hero_campaign_001", "王旗骑士", "player")
	army.roster = BattleArmyData.new("army_player_campaign_001", "player", "player", hero)
	for index in range(1, 25):
		army.roster.units.append(BattleUnitData.new("campaign_soldier_%04d" % index, "militia", "player"))
	return army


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
