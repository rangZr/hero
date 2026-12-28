class_name BattleFormationLibrary
extends RefCounted

const PRESETS: Array[String] = ["line", "square", "circle", "wedge"]
const DISPLAY_NAMES: Dictionary = {
	"line": "横线阵",
	"square": "方阵",
	"circle": "圆阵",
	"wedge": "锥形阵",
}

static func display_name(formation_id: String) -> String:
	return str(DISPLAY_NAMES.get(formation_id, formation_id))

static func resolve_overlaps(targets: Array[Vector2], radii: Array[float], gap: float = 0.3, iterations: int = 24) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for target in targets:
		result.append(target)
	if result.size() < 2 or radii.size() != result.size():
		return result
	for _iteration in range(iterations):
		var changed := false
		for i in range(result.size()):
			for j in range(i + 1, result.size()):
				var delta: Vector2 = result[j] - result[i]
				var distance := delta.length()
				var minimum_distance := maxf(0.05, radii[i] + radii[j] + gap)
				if distance >= minimum_distance:
					continue
				var direction := delta / distance if distance > 0.001 else Vector2.RIGHT.rotated(float(i + j) * 0.37)
				var correction := (minimum_distance - distance) * 0.5
				result[i] -= direction * correction
				result[j] += direction * correction
				changed = true
		if not changed:
			break
	return result

static func offsets(formation_id: String, count: int, spacing: float = 1.5, forward: Vector2 = Vector2(0.0, -1.0)) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if count <= 0:
		return result
	var local_forward := forward.normalized() if forward.length_squared() > 0.0 else Vector2(0.0, -1.0)
	var right := Vector2(-local_forward.y, local_forward.x)
	match formation_id:
		"line":
			for i in range(count):
				result.append(right * (float(i) - float(count - 1) * 0.5) * spacing)
		"square":
			var columns := maxi(1, int(ceil(sqrt(float(count)))))
			var rows := int(ceil(float(count) / float(columns)))
			for i in range(count):
				var column := i % columns
				var row := i / columns
				var lateral := (float(column) - float(columns - 1) * 0.5) * spacing
				var depth := (float(row) - float(rows - 1) * 0.5) * spacing
				result.append(right * lateral + local_forward * depth)
		"circle":
			if count == 1:
				result.append(Vector2.ZERO)
			else:
				var radius := maxf(spacing, float(count) * spacing / TAU)
				for i in range(count):
					var angle := TAU * float(i) / float(count)
					result.append(right * cos(angle) * radius + local_forward * sin(angle) * radius)
		"wedge":
			var row := 0
			var placed := 0
			while placed < count:
				var row_count := row + 1
				var depth := -float(row) * spacing
				for column in range(row_count):
					if placed >= count:
						break
					var lateral := (float(column) - float(row_count - 1) * 0.5) * spacing
					result.append(right * lateral + local_forward * depth)
					placed += 1
				row += 1
		_: 
			return offsets("square", count, spacing, local_forward)
	return result
