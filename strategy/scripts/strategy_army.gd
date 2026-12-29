class_name StrategyArmy
extends Node2D

## 骑手脚下为局部原点。镜头、格子与行动力由地图管理。
const INK := Color("#151c2b")
const NAVY := Color("#112953")
const BLUE := Color("#1d55ad")
const SILK := Color("#4c91e3")
const BRASS := Color("#aa6529")
const GOLD := Color("#f2ba49")
const LIGHT := Color("#fff1a5")
const STEEL := Color("#546578")
const SILVER := Color("#b2c7d4")
const WHITE := Color("#f4fcff")
const BAY := Color("#944b2d")
const CHESTNUT := Color("#d18044")
const DARK := Color("#48282a")
const BADGE_SIZE := Vector2(82, 25)
const ENEMY_COLORS := {NAVY: Color("#671a27"), BLUE: Color("#c12733"), SILK: Color("#ff7662")}

@export var hostile := false
var badge_side := 0
var _selected := false
var _moving := false
var _facing := 1.0
var _zoom := 1.0
var _wind := 0.0
var _stride := 0.0
var _elapsed := 0.0


func sync(is_selected: bool, moving: bool, direction: Vector2, camera_zoom: float, side: int = 0) -> void:
	var facing := _facing if is_zero_approx(direction.x) else signf(direction.x)
	if _selected == is_selected and _moving == moving and _facing == facing and _zoom == camera_zoom and badge_side == side:
		return
	badge_side = side
	_selected = is_selected
	_moving = moving
	_facing = facing
	_zoom = maxf(0.1, camera_zoom)
	if not moving:
		_stride = 0.0
	queue_redraw()


func hit(offset: Vector2) -> bool:
	# 偏移以地图像素为单位。相邻军团缩小时，命中范围与实际模型一起变化。
	var local_point := offset / scale
	var p := Vector2(local_point.x * _facing, local_point.y)
	return (p / Vector2(44, 20)).length_squared() <= 1.0 \
		or Rect2(-35, -51, 72, 50).has_point(p) \
		or Rect2(-20, -90, 37, 42).has_point(p) \
		or Rect2(20, -65, 28, 28).has_point(p) \
		or Rect2(-56, -122, 43, 49).has_point(p) \
		or _badge_rect().has_point(local_point)


func _process(delta: float) -> void:
	_elapsed += delta
	# 驻足时仅旗帜飘动，限制昂贵的矢量重绘频率。
	if _elapsed < (1.0 / 30.0 if _moving else 1.0 / 15.0):
		return
	_wind = wrapf(_wind + _elapsed * 3.5, 0.0, TAU)
	if _moving:
		_stride = wrapf(_stride + _elapsed * 11.0, 0.0, TAU)
	_elapsed = 0.0
	queue_redraw()


func _draw() -> void:
	draw_set_transform(Vector2(4, 3), 0, Vector2(1, 0.38))
	for radius in [39, 32, 23]:
		draw_circle(Vector2.ZERO, radius, Color("#17201944"), true, -1, true)
	if _selected:
		draw_set_transform(Vector2.ZERO, 0, Vector2(1, 0.48))
		draw_arc(Vector2.ZERO, 44, 0, TAU, 80, Color("#503510c9"), 6, true)
		draw_arc(Vector2.ZERO, 44, 0, TAU, 80, GOLD, 3.8, true)
		draw_arc(Vector2.ZERO, 44, -PI, 0, 40, LIGHT, 2.4, true)
		draw_arc(Vector2.ZERO, 39, 0, PI, 40, LIGHT, 1.5, true)
		for angle in [0, PI * 0.5, PI, PI * 1.5]:
			draw_set_transform(Vector2(cos(angle) * 44, sin(angle) * 21), angle)
			_poly([-5, 0, 0, -4, 6, 0, 0, 4], LIGHT, BRASS)

	var mirror := Vector2(_facing, 1.0)
	draw_set_transform(Vector2.ZERO, 0, mirror)
	_leg(true, false, -1.0)
	_leg(false, false, 1.0)
	_leg(true, true, 1.0)
	_leg(false, true, -1.0)
	var bounce := -absf(sin(_stride)) * 2.0
	draw_set_transform(Vector2(0, bounce), 0, mirror)
	_horse()
	_standard()
	draw_set_transform(Vector2(0, bounce * 1.35), 0, mirror)
	_rider()
	_badge()


func _leg(hind: bool, near: bool, phase: float) -> void:
	var step_x := sin(_stride) * phase * 8.5
	var lift := maxf(0.0, cos(_stride) * phase) * 5.0 if _moving else 0.0
	var side := -4.0 if near else 4.0
	var root := Vector2((-18 if hind else 16) + side, -31)
	var knee := root + Vector2((4 if hind else 0) + step_x * 0.4, 11 - lift * 0.5)
	var ankle := Vector2(root.x + (-5 if hind else 2) + step_x, (2 if near else -6) - lift)
	var hock := Vector2(ankle.x + (-2 if hind else 1), ankle.y - 10)
	var foot := ankle + Vector2(2, 4)
	var joints := PackedVector2Array([root, knee, hock, ankle])
	draw_polyline(joints, INK, 6.5, true)
	draw_polyline(joints, BAY if near else DARK, 4, true)
	draw_line(root, knee, BAY if near else DARK, 7, true)
	draw_line(hock, ankle, SILVER if near else STEEL, 3, true)
	draw_line(ankle, foot, INK, 7, true)
	draw_line(ankle, foot, STEEL if near else DARK, 3, true)


func _horse() -> void:
	var swish := sin(_stride) * 3.0
	_poly([-24,-44, -36,-42, -42,-34, -44,-22, -52+swish,-15, -42,-16, -36,-22, -32,-33, -24,-36], DARK, INK)
	_line([-37,-37, -41,-24, -45+swish,-19], BAY, 2)
	# 马身、胸肩与鬃毛。以暖色大面衬出蓝色鞍毯。
	_poly([-33,-37, -27,-45, -17,-47, 7,-44, 19,-56, 29,-59, 34,-49, 27,-29, 20,-21, 4,-18, -13,-20, -23,-23, -31,-29], BAY, INK, 2)
	_poly([-31,-31, -23,-27, 4,-24, 23,-31, 19,-22, 4,-19, -19,-22], DARK)
	_poly([-31,-36, -27,-43, -20,-44, -23,-38, -30,-33], CHESTNUT)
	_poly([7,-45, 14,-57, 23,-63, 30,-59, 19,-51, 11,-36, 5,-39], DARK, INK)
	_poly([14,-40, 21,-53, 27,-54, 24,-40, 17,-32], CHESTNUT)
	_poly([9,-44, 16,-36, 26,-33, 23,-28, 11,-33, 5,-40], GOLD, DARK)
	draw_circle(Vector2(19,-33), 3, INK)
	draw_circle(Vector2(19,-33), 2, LIGHT)
	# 马头、面甲、眼与缰绳。
	_poly([23,-56, 21,-66, 28,-62, 34,-66, 33,-59, 46,-48, 44,-42, 37,-40, 32,-45, 26,-46, 22,-51], BAY, INK, 2)
	_poly([28,-60, 33,-59, 45,-48, 40,-46, 35,-54, 29,-54], SILVER, INK)
	_line([29,-59, 34,-57, 42,-49], WHITE, 1.5)
	_poly([37,-43, 40,-48, 46,-48, 45,-42, 40,-40], DARK, INK)
	_line([26,-59, 29,-48, 38,-43, 41,-49], GOLD, 2)
	draw_circle(Vector2(32,-52), 2, INK)
	draw_circle(Vector2(32.5,-52.5), 0.8, WHITE)
	_line([38,-43, 32,-38, 23,-39, 11,-47], INK, 2)
	# 双层马衣和鞍具。
	_poly([-24,-45, 8,-45, 13,-26, -2,-17, -25,-25], NAVY, INK, 2)
	_poly([-22,-43, 6,-43, 10,-28, -2,-20, -23,-27], BLUE, GOLD)
	_poly([-21,-40, -12,-37, -17,-28, -21,-29], SILK)
	_poly([-19,-47, 9,-47, 7,-39, -16,-39], DARK, INK)


func _standard() -> void:
	var wave := sin(_wind) * 2.0
	_line([-14,-46, -17,-117], INK, 5)
	_line([-14,-46, -17,-117], BRASS, 3)
	_line([-13,-46, -16,-117], LIGHT, 1)
	_poly([-17,-126, -13,-117, -17,-112, -21,-117], GOLD, INK)
	_poly([-17,-124, -17,-114, -20,-117], LIGHT)
	_poly([-18,-113, -30,-115, -45,-111+wave, -58,-113+wave, -52,-97+wave, -57,-81+wave, -44,-80+wave, -29,-84, -17,-82], GOLD, INK, 2)
	_poly([-19,-111, -30,-113, -44,-109+wave, -55,-110+wave, -50,-97+wave, -54,-83+wave, -44,-82+wave, -30,-86, -19,-84], BLUE)
	_poly([-49,-109+wave, -55,-110+wave, -50,-97+wave, -54,-83+wave, -48,-83+wave, -45,-98+wave], NAVY)
	_poly([-42,-109+wave, -31,-112, -35,-106, -44,-97+wave], SILK)
	_poly([-25,-112, -19,-111, -19,-85, -23,-86], NAVY)
	var crest_y := -98.0 + wave * 0.45
	if hostile:
		# 敌旗使用白色菱纹，缩小时也可按图案区分。
		_poly([-36,crest_y-10, -27,crest_y, -36,crest_y+10, -45,crest_y], WHITE, INK)
		_poly([-36,crest_y-5, -32,crest_y, -36,crest_y+5, -40,crest_y], NAVY)
		return
	_poly([-44,crest_y-3, -39,crest_y, -35,crest_y-7, -31,crest_y, -26,crest_y-3, -29,crest_y+4, -41,crest_y+4], GOLD, BRASS, 1)
	_line([-41,crest_y+6, -29,crest_y+6], LIGHT, 2)
	draw_circle(Vector2(-35, crest_y-7), 1.5, LIGHT)


func _rider() -> void:
	# 迎风披风、胸铠、骑靴和护膝。
	var hem := sin(_wind + _stride) * 2
	_poly([-6,-68, -18,-60, -29,-49, -42,-45+hem, -32,-40+hem, -25,-34, -6,-40, -1,-59], NAVY, INK, 2)
	_poly([-7,-64, -18,-58, -29,-48, -39,-45+hem, -29,-43, -11,-49], BLUE)
	_line([-7,-65, -19,-57, -29,-48, -40,-45+hem], SILK, 2)
	_line([-39,-44+hem, -30,-40+hem, -25,-35, -14,-38], GOLD, 1.6)
	_poly([-9,-62, 1,-67, 8,-61, 7,-50, 4,-44, -10,-44], STEEL, INK, 2)
	_poly([-3,-62, 6,-61, 6,-52, 0,-48], SILVER)
	_poly([-10,-45, 0,-46, 8,-38, 2,-28, 7,-25, 5,-22, -6,-23, -4,-35, -12,-39], DARK, INK, 2)
	_poly([-11,-43, -2,-44, 5,-37, -2,-33, -11,-38], STEEL, INK)
	_line([-9,-42, -3,-42, 3,-37], SILVER, 2)
	_line([-11,-47, 5,-47], GOLD, 3)
	draw_circle(Vector2(3,-36), 4, INK)
	draw_circle(Vector2(3,-36), 3, SILVER)
	_line([-4,-26, 2,-26], GOLD, 2)
	# 带羽饰的金冠、头盔与面甲。
	_poly([0,-80, -4,-89, -14,-93, -24,-90, -31,-82, -20,-85, -11,-84, -5,-79], BLUE, INK, 2)
	_line([-26,-86, -17,-91, -7,-89, -4,-85], SILK, 2)
	_poly([-10,-75, -5,-82, 4,-82, 10,-76, 10,-66, 5,-62, -4,-64, -9,-68], STEEL, INK, 2)
	_poly([-8,-75, -4,-81, 3,-81, 7,-76], SILVER)
	_poly([-2,-71, 11,-73, 9,-66, 5,-63, -1,-65], SILVER, INK)
	_line([0,-72, 10,-73], INK, 3)
	_line([3,-69, 3,-66], STEEL, 1.4)
	_line([6,-69, 6,-66], STEEL, 1.4)
	_poly([-10,-75, -12,-82, -6,-79, -2,-85, 3,-80, 9,-83, 9,-76], GOLD, BRASS)
	_line([-10,-75, 9,-76], LIGHT, 1.6)
	draw_circle(Vector2(-1,-79), 1.8, NAVY)
	# 肩甲的亮边与持缰的臂铠。
	_poly([-9,-59, -2,-60, 2,-53, 11,-53, 15,-49, 12,-45, -2,-46, -10,-53], STEEL, INK, 2)
	_line([-6,-57, 0,-51, 10,-51], SILVER, 2.5)
	_line([8,-53, 8,-46], GOLD, 2)
	_poly([-15,-57, -13,-63, -7,-66, 0,-63, 2,-56, -4,-52, -13,-53], STEEL, INK, 2)
	_poly([-14,-58, -12,-62, -7,-65, -1,-62, -2,-59, -10,-57], SILVER)
	_line([-12,-61, -7,-64, -3,-62], WHITE, 2)
	_line([-14,-55, -6,-54, 1,-57], GOLD, 2)


func _badge_rect() -> Rect2:
	var size := BADGE_SIZE / minf(_zoom, 1.0)
	if badge_side != 0:
		var gap := clampf((1.0 - scale.x) * 100, 12, 62) + 4.0 / minf(_zoom, 1.0)
		return Rect2(Vector2(gap if badge_side > 0 else -gap - size.x, -131 - size.y), size)
	return Rect2(Vector2(-8 if _facing > 0 else 8 - size.x, -94 - size.y), size)


func _badge() -> void:
	var rect := _badge_rect()
	draw_set_transform(rect.position, 0, Vector2.ONE / minf(_zoom, 1.0))
	var background := Color("#631c25f5") if hostile else Color("#101f36f5")
	_poly([0,5, 5,0, 77,0, 82,5, 82,20, 77,25, 5,25, 0,20], background, GOLD)
	var font := ThemeDB.fallback_font
	var baseline := (BADGE_SIZE.y - font.get_height(16)) * 0.5 + font.get_ascent(16)
	draw_string(font, Vector2(0,baseline), "敌方军团" if hostile else "鎏顶王国",
		HORIZONTAL_ALIGNMENT_CENTER, BADGE_SIZE.x, 16, WHITE if hostile else LIGHT)


func _points(coords: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(0, coords.size(), 2):
		points.append(Vector2(coords[i], coords[i + 1]))
	return points


func _poly(coords: Array, fill: Color, edge := Color.TRANSPARENT, width := 1.5) -> void:
	var points := _points(coords)
	draw_colored_polygon(points, ENEMY_COLORS.get(fill, fill) if hostile else fill)
	if edge.a > 0.0:
		points.append(points[0])
		draw_polyline(points, edge, width, true)


func _line(coords: Array, color: Color, width: float) -> void:
	draw_polyline(_points(coords), ENEMY_COLORS.get(color, color) if hostile else color, width, true)
