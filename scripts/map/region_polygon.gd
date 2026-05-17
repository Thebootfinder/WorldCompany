## Nœud de rendu pour un polygone géographique individuel.
## Utilise _draw() pour le remplissage et les bordures.
## Les positions écran (screen_points) sont mises à jour par GlobeView / ContinentView.
class_name RegionPolygon
extends Node2D

const COLOR_LAND_DEFAULT := Color(0.831, 0.773, 0.663, 1.0)   # #D4C5A9
const COLOR_LAND_HOVER   := Color(0.900, 0.850, 0.760, 1.0)   # légèrement plus clair
const COLOR_BORDER       := Color(0.580, 0.530, 0.450, 0.9)   # contour sombre
const BORDER_WIDTH       := 0.8

var screen_points: PackedVector2Array = PackedVector2Array()
var is_hovered:    bool = false
var show_border:   bool = false


func _draw() -> void:
	if screen_points.size() < 3:
		return

	# Remplissage — draw_colored_polygon attend un Color unique (pas PackedColorArray)
	var fill := COLOR_LAND_HOVER if is_hovered else COLOR_LAND_DEFAULT
	# Évite le spam d'erreur "triangulation failed" sur les polygones dégénérés
	if Geometry2D.triangulate_polygon(screen_points).is_empty():
		return
	draw_colored_polygon(screen_points, fill)

	# Contour uniquement en mode continent focalisé
	if show_border:
		var outline := PackedVector2Array(screen_points)
		outline.append(screen_points[0])
		draw_polyline(outline, COLOR_BORDER, BORDER_WIDTH, true)


func set_screen_points(points: PackedVector2Array) -> void:
	screen_points = points
	visible = points.size() >= 3
	queue_redraw()


func set_hovered(value: bool) -> void:
	if is_hovered == value:
		return
	is_hovered = value
	queue_redraw()


func set_show_border(value: bool) -> void:
	if show_border == value:
		return
	show_border = value
	queue_redraw()
