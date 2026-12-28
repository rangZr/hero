class_name BattleDataProvider
extends RefCounted

var _battle_counter: int = 0
var _original_request: BattleRequest

func _init() -> void:
	_original_request = _build_demo_request()

func new_battle_request() -> BattleRequest:
	_battle_counter += 1
	var id := "B01-%04d" % _battle_counter
	var request := _original_request.duplicate_data(id)
	request.seed = 1000 + _battle_counter
	return request

func original_request() -> BattleRequest:
	return _original_request.duplicate_data(_original_request.battle_id)

func _build_demo_request() -> BattleRequest:
	var request := BattleRequest.new("B01-PRACTICE", 1001)
	request.map_size = Vector2(64.0, 64.0)
	request.source = "independent_practice_demo"
	var player_hero := BattleHeroData.new("hero_player_001", "南境旗将", "player")
	var enemy_hero := BattleHeroData.new("hero_enemy_001", "北境旗将", "enemy")
	var player_army := BattleArmyData.new("army_player_001", "player", "player", player_hero)
	var enemy_army := BattleArmyData.new("army_enemy_001", "enemy", "enemy_ai", enemy_hero)
	for i in range(24):
		var suffix := "%03d" % (i + 1)
		player_army.units.append(BattleUnitData.new("player_soldier_" + suffix, "militia", "player"))
		enemy_army.units.append(BattleUnitData.new("enemy_soldier_" + suffix, "militia", "enemy"))
	request.armies = [player_army, enemy_army]
	return request
