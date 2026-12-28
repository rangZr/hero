class_name BattleSpellSystem
extends Node

const STARTING_SPIRIT: float = 35.0
const MAX_SPIRIT: float = 100.0
const SPIRIT_INTERVAL: float = 5.0
const SPIRIT_GAIN: float = 3.0
const SPELL_RADIUS: float = 6.0

const SPELLS: Dictionary = {
	"rally": {
		"display_name": "重整旗鼓",
		"cost": 30.0,
		"cooldown": 25.0,
		"radius": SPELL_RADIUS,
	},
	"haste": {
		"display_name": "传令疾行",
		"cost": 35.0,
		"cooldown": 30.0,
		"radius": SPELL_RADIUS,
	},
}

var units: Array = []
var heroes_by_faction: Dictionary = {}
var spirit_by_faction: Dictionary = {}
var cooldowns_by_faction: Dictionary = {}
var events: Array[Dictionary] = []
var elapsed: float = 0.0
var spirit_timer: float = 0.0

func setup(unit_array: Array, army_array: Array = []) -> void:
	units = unit_array
	heroes_by_faction.clear()
	spirit_by_faction.clear()
	cooldowns_by_faction.clear()
	events.clear()
	elapsed = 0.0
	spirit_timer = 0.0
	var starting_spirit_by_faction: Dictionary = {}
	for army in army_array:
		starting_spirit_by_faction[army.faction_id] = clampf(float(army.battle_spirit), 0.0, float(army.battle_spirit_max))
	for unit in units:
		if unit.data.is_hero:
			var hero_list: Array = heroes_by_faction.get(unit.data.faction_id, [])
			if unit not in hero_list:
				hero_list.append(unit)
			heroes_by_faction[unit.data.faction_id] = hero_list
			# BattleScene calls configure_hero with the request's effective leadership.
			# The fallback keeps standalone tests useful when no request is present.
			unit.command_radius = 17.5
		if not spirit_by_faction.has(unit.data.faction_id):
			spirit_by_faction[unit.data.faction_id] = float(starting_spirit_by_faction.get(unit.data.faction_id, STARTING_SPIRIT))
			cooldowns_by_faction[unit.data.faction_id] = {}

func configure_hero(hero_unit: BattleUnit, effective_leadership: int) -> void:
	if hero_unit == null:
		return
	hero_unit.command_radius = 10.0 + float(maxi(0, effective_leadership)) / 20.0
	var hero_list: Array = heroes_by_faction.get(hero_unit.data.faction_id, [])
	if hero_unit not in hero_list:
		hero_list.append(hero_unit)
	heroes_by_faction[hero_unit.data.faction_id] = hero_list

func tick(delta: float, battle_running: bool) -> void:
	if delta <= 0.0:
		return
	for faction_id in cooldowns_by_faction.keys():
		var faction_cooldowns: Dictionary = cooldowns_by_faction[faction_id]
		for spell_id in faction_cooldowns.keys():
			faction_cooldowns[spell_id] = maxf(0.0, float(faction_cooldowns[spell_id]) - delta)
	if not battle_running:
		return
	elapsed += delta
	spirit_timer += delta
	while spirit_timer >= SPIRIT_INTERVAL:
		spirit_timer -= SPIRIT_INTERVAL
		for faction_id in spirit_by_faction.keys():
			spirit_by_faction[faction_id] = minf(MAX_SPIRIT, float(spirit_by_faction[faction_id]) + SPIRIT_GAIN)
			events.append({"type": "battle_spirit_gain", "amount": SPIRIT_GAIN, "time": elapsed})

func get_battle_spirit(faction_id: String = "player") -> float:
	return float(spirit_by_faction.get(faction_id, 0.0))

func get_cooldown(spell_id: String, faction_id: String = "player") -> float:
	var faction_cooldowns: Dictionary = cooldowns_by_faction.get(faction_id, {})
	return float(faction_cooldowns.get(spell_id, 0.0))

func get_spell_info(spell_id: String) -> Dictionary:
	return SPELLS.get(spell_id, {})

func get_caster(faction_id: String = "player") -> BattleUnit:
	var hero_list: Array = heroes_by_faction.get(faction_id, [])
	for hero in hero_list:
		if hero != null and is_instance_valid(hero) and hero.is_combat_capable() and not hero.routed and not hero.regrouping:
			return hero
	return null

func caster_is_available(faction_id: String = "player") -> bool:
	var hero := get_caster(faction_id)
	return hero != null and hero.is_combat_capable() and not hero.routed and not hero.regrouping

func morale_loss_multiplier(unit: BattleUnit) -> float:
	if unit == null or unit.data == null or unit.data.is_hero:
		return 1.0
	var hero_list: Array = heroes_by_faction.get(unit.data.faction_id, [])
	for hero in hero_list:
		if hero == null or not is_instance_valid(hero) or not hero.is_combat_capable() or hero.routed or hero.regrouping:
			continue
		if hero.position.distance_to(unit.position) <= hero.command_radius:
			return 0.85
	return 1.0

func valid_targets(spell_id: String, faction_id: String, target_position: Vector2) -> Array:
	if not SPELLS.has(spell_id) or not caster_is_available(faction_id):
		return []
	var result: Array = []
	var hero := get_caster(faction_id)
	var radius: float = float(SPELLS[spell_id].radius)
	for unit in units:
		if unit.data.faction_id != faction_id or unit.data.is_hero:
			continue
		if not unit.is_combat_capable() or unit.scattered:
			continue
		if spell_id == "haste" and (unit.routed or unit.regrouping):
			continue
		if spell_id == "rally" and unit.regrouping:
			continue
		if hero.position.distance_to(unit.position) > hero.command_radius:
			continue
		if target_position.distance_to(unit.position) <= radius:
			if spell_id == "rally" and unit.routed and not _safe_for_rally(unit):
				continue
			result.append(unit)
	return result

func can_cast(spell_id: String, faction_id: String, target_position: Vector2) -> Dictionary:
	if not SPELLS.has(spell_id):
		return {"valid": false, "reason": "unknown_spell", "targets": []}
	if not caster_is_available(faction_id):
		return {"valid": false, "reason": "hero_unavailable", "targets": []}
	var info: Dictionary = SPELLS[spell_id]
	var cooldown := get_cooldown(spell_id, faction_id)
	if cooldown > 0.0:
		return {"valid": false, "reason": "cooldown", "cooldown": cooldown, "targets": []}
	var spirit := get_battle_spirit(faction_id)
	var cost := float(info.cost)
	if spirit + 0.001 < cost:
		return {"valid": false, "reason": "insufficient_spirit", "missing": cost - spirit, "targets": []}
	var targets := valid_targets(spell_id, faction_id, target_position)
	if targets.is_empty():
		return {"valid": false, "reason": "no_valid_target", "targets": []}
	return {"valid": true, "reason": "", "targets": targets, "cost": cost}

func cast(spell_id: String, faction_id: String, target_position: Vector2) -> Dictionary:
	var check := can_cast(spell_id, faction_id, target_position)
	if not bool(check.valid):
		return check
	var info: Dictionary = SPELLS[spell_id]
	spirit_by_faction[faction_id] = maxf(0.0, get_battle_spirit(faction_id) - float(info.cost))
	var faction_cooldowns: Dictionary = cooldowns_by_faction.get(faction_id, {})
	faction_cooldowns[spell_id] = float(info.cooldown)
	cooldowns_by_faction[faction_id] = faction_cooldowns
	var targets: Array = check.targets
	if spell_id == "rally":
		_apply_rally(targets)
	elif spell_id == "haste":
		_apply_haste(targets)
	var event := {
		"type": "spell_cast",
		"spell_id": spell_id,
		"faction_id": faction_id,
		"target_position": target_position,
		"target_ids": _unit_ids(targets),
		"cost": float(info.cost),
		"time": elapsed,
	}
	events.append(event)
	return {"valid": true, "reason": "", "targets": targets, "cost": float(info.cost), "spirit": get_battle_spirit(faction_id)}

func _apply_rally(targets: Array) -> void:
	for unit in targets:
		if unit.routed:
			unit.routed = false
			unit.regrouping = false
			unit.route_time = 0.0
			unit.regroup_time = 0.0
			unit.command_target = Vector2.INF
			unit.movement_waypoints.clear()
			unit.set_morale(maxf(unit.morale, 40.0))
		else:
			unit.add_morale(25.0)

func _apply_haste(targets: Array) -> void:
	for unit in targets:
		if unit.is_commandable():
			unit.apply_haste(1.25, 6.0)

func _safe_for_rally(unit: BattleUnit) -> bool:
	for other in units:
		if other.data.faction_id == unit.data.faction_id:
			continue
		if not other.is_combat_capable() or other.routed or other.regrouping:
			continue
		if other.position.distance_to(unit.position) <= 6.0:
			return false
	return true

func _unit_ids(targets: Array) -> Array[String]:
	var result: Array[String] = []
	for unit in targets:
		result.append(unit.data.unit_id)
	return result
