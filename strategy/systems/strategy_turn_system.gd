class_name StrategyTurnSystem
extends RefCounted

const DAYS_PER_WEEK := 7

var day := 1
var _unlocked_at := 0


static func week_for(date: int) -> int:
	return 1 + floori(float(date - 1) / DAYS_PER_WEEK)


static func starts_new_week(date: int) -> bool:
	return date > 1 and (date - 1) % DAYS_PER_WEEK == 0


func end_day(movement: StrategyMovementSystem) -> bool:
	var now := Time.get_ticks_msec()
	if now < _unlocked_at or movement.army.disbanded or movement.defending():
		return false
	# 先丢弃未结算的动画，保留目的地。连击只推进一次。
	_unlocked_at = now + 500
	movement.pause()
	day += 1
	movement.draw_opponent = ""
	for army: StrategyArmyData in [movement.army, movement.opponent]:
		if army != null and not army.disbanded:
			army.recover_day()
	return true
