class_name StrategyMeadow
extends Node2D

const MEADOW_SHADER := preload("res://strategy/resources/meadow.gdshader")
const MAX_TUFTS := 6500
const PAPER_MARGIN := 8192.0

var _extent := Vector2.ZERO
var _plants: MeshInstance2D


func setup(map_pixels: Vector2) -> void:
	if map_pixels == _extent:
		return
	_extent = map_pixels
	var rng := RandomNumberGenerator.new()
	rng.seed = 17731
	if _plants == null:
		var surface := ShaderMaterial.new()
		surface.shader = MEADOW_SHADER
		surface.set_shader_parameter("grain", _make_grain(rng))
		material = surface
		_plants = MeshInstance2D.new()
		add_child(_plants)
	(material as ShaderMaterial).set_shader_parameter("map_pixels", _extent)
	rng.seed = 76123
	_plants.mesh = _make_plants(rng)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, _extent).grow(PAPER_MARGIN), Color.WHITE)


func _make_grain(rng: RandomNumberGenerator) -> Texture2D:
	var samples := PackedInt32Array()
	samples.resize(128 * 128)
	for i in samples.size():
		samples[i] = rng.randi() - 2147483648
	var image := Image.create_from_data(128, 128, false, Image.FORMAT_RGBA8, samples.to_byte_array())
	return ImageTexture.create_from_image(image)


# Batch the fine blades, shadow strokes and scattered blossoms into one
# static mesh. Plant density never changes the walkable surface.
func _make_plants(rng: RandomNumberGenerator) -> ArrayMesh:
	var vertices := PackedVector2Array()
	var colors := PackedColorArray()
	var count := clampi(roundi(_extent.x * _extent.y / 1600.0), 1, MAX_TUFTS)
	for i in count:
		var base := Vector2(rng.randf(), rng.randf()) * (_extent - Vector2(32, 24)) + Vector2(16, 15)
		var size := rng.randf_range(3.0, 9.0)
		var shadow := Color(0.16, 0.28, 0.13, 0.29)
		var pale := Color(0.85, 0.88, 0.43, rng.randf_range(0.33, 0.64))
		var green := Color(0.22, 0.37, 0.16, rng.randf_range(0.39, 0.72))
		vertices.append_array([base + Vector2(-size, 0), base + Vector2(size, -0.22 * size), base + Vector2(size, 0.4 * size)])
		colors.append_array([shadow, shadow, Color(shadow, 0.0)])
		var flowering := rng.randf() < 0.036
		var petal := Color("fff4cb") if rng.randf() < 0.64 else Color("ffda71")
		for blade in rng.randi_range(3, 7):
			var spread := rng.randf_range(-0.92, 0.92)
			var root := base + Vector2(spread, rng.randf_range(-0.22, 0.22)) * size
			var height := size * rng.randf_range(0.43, 1.2)
			var tip := root + Vector2(0.55 * spread + 0.24, -1.0) * height
			var width := Vector2(0.18 * height, 0)
			vertices.append_array([root - width, root + width, tip])
			colors.append_array([green, green, pale if blade % 2 == 0 else green])
			if flowering and blade % 2 == 0:
				var left := tip - Vector2(1.9, 0)
				var right := tip + Vector2(1.9, 0)
				vertices.append_array([left, right, tip + Vector2(0, 1.6), left, right, tip - Vector2(0, 1.7)])
				colors.append_array([petal, petal, Color("bb7a31"), petal, petal, petal])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result
