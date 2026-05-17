## Vue continent — affiche les pays d'un continent via projection Lambert.
## Utilise un Camera2D pour le zoom/panoramique.
class_name ContinentView
extends Node2D

signal country_hovered(country_name: String)
signal country_unhovered()

const OCEAN_COLOR := Color(0.178, 0.290, 0.290, 1.0)
const LAMBERT_SCALE := 600.0

## Pays affichés dans cette vue : chargés par show_continent().
var _polygon_entries: Array = []  # { country_name, node: RegionPolygon, lonlat }
var _hovered_country: String = ""
var _dragging: bool = false

## Référence au Camera2D défini dans world_map.tscn (enfant de ContinentView).
@onready var _camera: Camera2D = $Camera2D


func _ready() -> void:
	pass  # Camera2D.enabled = false déjà défini dans world_map.tscn


func enable_camera() -> void:
	_camera.enabled = true


func disable_camera() -> void:
	_camera.enabled = false


## Affiche les pays du continent sélectionné.
## continent_data : { name, centroid: [lon, lat], countries: [String] }
## all_countries   : Array de { name, continent, polygons, centroid }
func show_continent(continent_data: Dictionary, all_countries: Array) -> void:
	_clear()

	var center_lon: float = continent_data.centroid[0]
	var center_lat: float = continent_data.centroid[1]
	var target_names: Array = continent_data.countries

	var projected_polygons: Array[PackedVector2Array] = []

	for country in all_countries:
		if country.name not in target_names:
			continue
		for poly_raw in country.polygons:
			var lonlat := _to_packed(poly_raw)
			var projected: PackedVector2Array = MapProjection.project_polygon_lambert(
				lonlat, center_lon, center_lat, LAMBERT_SCALE
			)
			if projected.size() < 3:
				continue

			var node := RegionPolygon.new()
			node.set_screen_points(projected)
			add_child(node)
			_polygon_entries.append({
				"country_name": country.name,
				"node": node,
				"lonlat": lonlat,
			})
			projected_polygons.append(projected)

	# Centre la caméra sur le bounding rect du continent
	var bounds := MapProjection.bounding_rect(projected_polygons)
	if not bounds.has_area():
		return

	var target_pos := bounds.get_center()
	_camera.position = target_pos

	# Calcule le zoom pour que le continent tienne dans la fenêtre
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var zoom_x := viewport_size.x / (bounds.size.x * 1.2)
	var zoom_y := viewport_size.y / (bounds.size.y * 1.2)
	_camera.zoom = Vector2(min(zoom_x, zoom_y), min(zoom_x, zoom_y))


func _clear() -> void:
	for entry in _polygon_entries:
		entry.node.queue_free()
	_polygon_entries.clear()
	_hovered_country = ""


# ── Interaction ────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if not visible or _camera == null:
		return

	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		# get_local_mouse_position() tient compte du Camera2D (zoom + pan)
		_handle_hover(get_local_mouse_position())
		# Drag pour panoramique (clic gauche maintenu)
		if _dragging:
			_camera.position -= motion.relative / _camera.zoom

	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_dragging = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_zoom_at_mouse(1.15)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_zoom_at_mouse(1.0 / 1.15)

func _handle_hover(local_mouse: Vector2) -> void:
	var country := _country_at(local_mouse)
	if country == _hovered_country:
		return
	_hovered_country = country
	for entry in _polygon_entries:
		(entry.node as RegionPolygon).set_hovered(entry.country_name == country and country != "")
	if country == "":
		country_unhovered.emit()
	else:
		country_hovered.emit(country)


func _country_at(local_mouse: Vector2) -> String:
	# local_mouse est dans l'espace local de ContinentView (Camera2D compensé)
	for entry in _polygon_entries:
		var node := entry.node as RegionPolygon
		if not node.visible or node.screen_points.size() < 3:
			continue
		if Geometry2D.is_point_in_polygon(local_mouse, node.screen_points):
			return entry.country_name
	return ""


## Zoom centré sur le curseur (conserve la position monde sous la souris).
func _zoom_at_mouse(factor: float) -> void:
	var mouse_before := get_local_mouse_position()
	var new_zoom := (_camera.zoom * factor).clamp(Vector2(0.2, 0.2), Vector2(30.0, 30.0))
	_camera.zoom = new_zoom
	var mouse_after := get_local_mouse_position()
	_camera.position += mouse_before - mouse_after


static func _to_packed(raw: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(raw.size())
	for i in range(raw.size()):
		out[i] = Vector2(raw[i][0], raw[i][1])
	return out
