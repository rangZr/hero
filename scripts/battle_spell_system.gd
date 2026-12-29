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
var heroes_by_army: Dictionary = {}
var spirit_by_army: Dictionary = {}
var cooldowns_by_army: Dictionary = {}
var _default_army_by_faction: Dictionary = {}
var events: Array[Dictionary] = []
var elapsed: float = 0.0
var spirit_timer: float = 0.0

func setup(unit_array: Array, army_array: Array = []) -> void:
	units = unit_array
	heroes_by_army.clear()
	spirit_by_army.clear()
	cooldowns_by_army.clear()
	_default_army_by_faction.clear()
	events.clear()
	elapsed = 0.0
	spirit_timer = 0.0
	var leadership: Dictionary = {}
	for army: BattleArmyData in army_array:
		# The original faction API resolves to the player's own army, even
		# if the provider put its AI ally first in the request.
		if army.control_mode == "player" or not _default_army_by_faction.has(army.faction_id):
			_default_army_by_faction[army.faction_id] = army.army_id
		spirit_by_army[army.army_id] = clampf(army.battle_spirit, 0.0, army.battle_spirit_max)
		cooldowns_by_army[army.army_id] = {}
		if army.hero != null:
			leadership[army.army_id] = army.hero.effective_leadership()
	for unit: BattleUnit in units:
		var army_id := _army_key(unit.army_id)
		if unit.data.is_hero:
			configure_hero(unit, int(leadership.get(army_id, 150)))
		if not spirit_by_army.has(army_id):
			spirit_by_army[army_id] = STARTING_SPIRIT
			cooldowns_by_army[army_id] = {}

func configure_hero(hero_unit: BattleUnit, effective_leadership: int) -> void:
	if hero_unit == null:
		return
	hero_unit.command_radius = 10.0 + float(maxi(0, effective_leadership)) / 20.0
	heroes_by_army[_army_key(hero_unit.army_id)] = hero_unit

func _army_key(army_or_faction: String) -> String:
	return str(_default_army_by_faction.get(army_or_faction, army_or_faction))

func tick(delta: float, battle_running: bool) -> void:
	if delta <= 0.0:
		return
	for army_cooldowns: Dictionary in cooldowns_by_army.values():
		for spell_id in army_cooldowns.keys():
			army_cooldowns[spell_id] = maxf(0.0, float(army_cooldowns[spell_id]) - delta)
	if not battle_running:
		return
	elapsed += delta
	spirit_timer += delta
	while spirit_timer >= SPIRIT_INTERVAL:
		spirit_timer -= SPIRIT_INTERVAL
		for army_id in spirit_by_army.keys():
			spirit_by_army[army_id] = minf(MAX_SPIRIT, float(spirit_by_army[army_id]) + SPIRIT_GAIN)
			events.append({"type": "battle_spirit_gain", "army_id": army_id, "amount": SPIRIT_GAIN, "time": elapsed})

func get_battle_spirit(faction_id: String = "player") -> float:
	return float(spirit_by_army.get(_army_key(faction_id), 0.0))

func get_cooldown(spell_id: String, faction_id: String = "player") -> float:
	var army_cooldowns: Dictionary = cooldowns_by_army.get(_army_key(faction_id), {})
	return float(army_cooldowns.get(spell_id, 0.0))

func get_spell_info(spell_id: String) -> Dictionary:
	return SPELLS.get(spell_id, {})

func get_caster(faction_id: String = "player") -> BattleUnit:
	var hero: BattleUnit = heroes_by_army.get(_army_key(faction_id))
	if is_instance_valid(hero) and hero.is_combat_capable() and not hero.routed and not hero.regrouping:
		return hero
	return null

func caster_is_available(faction_id: String = "player") -> bool:
	return get_caster(faction_id) != null

func morale_loss_multiplier(unit: BattleUnit) -> float:
	if unit == null or unit.data == null or unit.data.is_hero:
		return 1.0
	var hero := get_caster(unit.army_id)
	if hero != null and hero.position.distance_to(unit.position) <= hero.command_radius:
		return 0.85
	return 1.0

func valid_targets(spell_id: String, faction_id: String, target_position: Vector2) -> Array:
	if not SPELLS.has(spell_id) or not caster_is_available(faction_id):
		return []
	var result: Array = []
	var hero := get_caster(faction_id)
	var radius: float = float(SPELLS[spell_id].radius)
	for unit in units:
		if unit.army_id != hero.army_id or unit.data.is_hero:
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
	var army_id := _army_key(faction_id)
	spirit_by_army[army_id] = maxf(0.0, get_battle_spirit(faction_id) - float(info.cost))
	cooldowns_by_army[army_id][spell_id] = float(info.cooldown)
	var targets: Array = check.targets
	if spell_id == "rally":
		_apply_rally(targets)
	elif spell_id == "haste":
		_apply_haste(targets)
	var event := {
		"type": "spell_cast",
		"spell_id": spell_id,
		"army_id": army_id,
		"faction_id": get_caster(faction_id).data.faction_id,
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
