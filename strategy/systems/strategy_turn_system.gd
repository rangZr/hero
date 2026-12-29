class_name StrategyTurnSystem
extends RefCounted

var day := 1
var _unlocked_at := 0


func end_day(movement: StrategyMovementSystem) -> bool:
	var now := Time.get_ticks_msec()
	if now < _unlocked_at:
		return false
	# 先丢弃未结算的动画，保留目的地。连击只推进一次。
	_unlocked_at = now + 500
	movement.pause()
	day += 1
	movement.army.ap = StrategyArmyData.DAILY_AP
	return true
