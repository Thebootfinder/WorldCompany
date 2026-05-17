## Scène de détail pays — affichée sur double-clic depuis le globe.
## Projette les polygones du pays (équirectangulaire corrigée latitude) à l'échelle de l'écran.
## Affiche : nom, continent, capitale, population + bouton retour globe.
class_name CountryDetail
extends Node2D

const OCEAN_COLOR  := Color(0.178, 0.290, 0.290, 1.0)   # #2D4A4A
const LAND_COLOR   := Color(0.831, 0.773, 0.663, 1.0)   # #D4C5A9
const BORDER_COLOR := Color(0.580, 0.530, 0.450, 0.9)
const PANEL_BG     := Color(0.07, 0.12, 0.12, 0.97)
const TEXT_BEIGE   := Color(0.831, 0.773, 0.663, 1.0)
const PADDING      := 0.68  ## part de l'écran occupée par les polygones

## Polygones projetés en coordonnées écran.
var _projected: Array = []   ## Array[PackedVector2Array]


func _ready() -> void:
	var country: Dictionary = GameState.current_country
	if country.is_empty():
		push_warning("CountryDetail: GameState.current_country est vide")
		return
	_project_polygons(country)
	_build_ui(country)
	queue_redraw()


func _draw() -> void:
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp_size), OCEAN_COLOR)
	for poly: PackedVector2Array in _projected:
		if poly.size() < 3:
			continue
		draw_colored_polygon(poly, LAND_COLOR)
		## Bordures : draw_polyline + draw_line de fermeture (évite PackedVector2Array copy)
		draw_polyline(poly, BORDER_COLOR, 1.5, false)
		draw_line(poly[poly.size() - 1], poly[0], BORDER_COLOR, 1.5, false)


## Projette tous les polygones du pays en coordonnées écran.
## Projection équirectangulaire corrigée : x = (lon - lon0) * cos(lat0), y = -(lat - lat0)
## Mise à l'échelle pour tenir dans PADDING × viewport.
func _project_polygons(country: Dictionary) -> void:
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	## Utiliser uniquement le polygone cliqué si disponible, tous sinon (fallback).
	var polys_to_show: Array
	var clicked: Array = GameState.clicked_polygon_raw
	if not clicked.is_empty():
		polys_to_show = [clicked]  ## Un seul polygone : exactement celui double-cliqué
	else:
		polys_to_show = country.get("polygons", [])
	if polys_to_show.is_empty():
		return

	## Centroïde calculé sur les seuls polygones affichés (plus précis qu'un centroïde global).
	var lon_sum: float = 0.0
	var lat_sum: float = 0.0
	var total_pts: int = 0
	for poly: Array in polys_to_show:
		for pt: Array in poly:
			lon_sum += float(pt[0])
			lat_sum += float(pt[1])
			total_pts += 1
	var lon0: float     = lon_sum / maxf(total_pts, 1.0)
	var lat0: float     = lat_sum / maxf(total_pts, 1.0)
	var cos_lat0: float = cos(deg_to_rad(lat0))

	## Bounding box en coordonnées projetées
	var bb_min := Vector2(INF, INF)
	var bb_max := Vector2(-INF, -INF)
	for poly: Array in polys_to_show:
		for pt: Array in poly:
			var px: float = (float(pt[0]) - lon0) * cos_lat0
			var py: float = -(float(pt[1]) - lat0)
			if px < bb_min.x: bb_min.x = px
			if py < bb_min.y: bb_min.y = py
			if px > bb_max.x: bb_max.x = px
			if py > bb_max.y: bb_max.y = py

	var span := bb_max - bb_min
	if span.x < 0.01: span.x = 0.01
	if span.y < 0.01: span.y = 0.01

	## Échelle uniforme pour tenir dans PADDING × viewport
	var s: float = minf(
		vp_size.x * PADDING / span.x,
		vp_size.y * PADDING / span.y
	)
	var bb_center: Vector2 = (bb_min + bb_max) * 0.5
	var screen_center: Vector2 = vp_size * 0.5

	for poly: Array in polys_to_show:
		var pts := PackedVector2Array()
		pts.resize(poly.size())
		for i in poly.size():
			var px: float = (float(poly[i][0]) - lon0) * cos_lat0
			var py: float = -(float(poly[i][1]) - lat0)
			pts[i] = screen_center + (Vector2(px, py) - bb_center) * s
		_projected.append(pts)


## Construit l'UI programmatiquement (même pattern que PauseMenu / MainMenu).
func _build_ui(country: Dictionary) -> void:
	## CanvasLayer UI au-dessus du dessin
	var ui_layer := CanvasLayer.new()
	ui_layer.layer = 10
	add_child(ui_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_layer.add_child(root)

	## ── Panneau info (haut-droite) ──────────────────────────────────────────
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(280.0, 0.0)
	panel.anchor_right  = 1.0
	panel.anchor_left   = 1.0
	panel.offset_left   = -296.0
	panel.offset_top    = 20.0
	panel.offset_right  = -16.0
	root.add_child(panel)

	var ps := StyleBoxFlat.new()
	ps.bg_color                    = PANEL_BG
	ps.set_border_width_all(1)
	ps.border_color                = Color(TEXT_BEIGE.r, TEXT_BEIGE.g, TEXT_BEIGE.b, 0.45)
	ps.corner_radius_top_left      = 8
	ps.corner_radius_top_right     = 8
	ps.corner_radius_bottom_left   = 8
	ps.corner_radius_bottom_right  = 8
	panel.add_theme_stylebox_override("panel", ps)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   14)
	margin.add_theme_constant_override("margin_right",  14)
	margin.add_theme_constant_override("margin_top",    12)
	margin.add_theme_constant_override("margin_bottom", 14)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	var country_name: String = country.get("name", "")
	var poly_name: String    = GameState.clicked_polygon_name
	var name_lbl := Label.new()
	if poly_name.is_empty() or poly_name == country_name:
		name_lbl.text = country_name
	else:
		name_lbl.text = country_name + " (" + poly_name + ")"
	name_lbl.add_theme_font_size_override("font_size", 22)
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	name_lbl.clip_text = true
	vbox.add_child(name_lbl)

	var continent: String = country.get("continent", "")
	var subregion: String = country.get("subregion", "")
	var cont_text: String = continent
	if not subregion.is_empty() and subregion != continent:
		cont_text = "%s  —  %s" % [continent, subregion]
	var cont_lbl := Label.new()
	cont_lbl.text = cont_text
	cont_lbl.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	cont_lbl.add_theme_font_size_override("font_size", 12)
	vbox.add_child(cont_lbl)

	vbox.add_child(HSeparator.new())

	var capital: String = country.get("capital", "")
	var cap_lbl := Label.new()
	cap_lbl.text = "Capitale : %s" % (capital if not capital.is_empty() else "—")
	cap_lbl.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	vbox.add_child(cap_lbl)

	var pop: int = country.get("population", 0)
	var pop_lbl := Label.new()
	pop_lbl.text = "Population : %s" % _format_pop(pop)
	pop_lbl.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	vbox.add_child(pop_lbl)

	## ── Bouton retour (haut-gauche) ─────────────────────────────────────────
	var back_btn := Button.new()
	back_btn.text = "← Retour au globe"
	back_btn.position = Vector2(16.0, 16.0)
	back_btn.custom_minimum_size = Vector2(160.0, 36.0)
	back_btn.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/world_map.tscn"))

	var bs_normal := StyleBoxFlat.new()
	bs_normal.bg_color                    = PANEL_BG
	bs_normal.set_border_width_all(1)
	bs_normal.border_color                = Color(TEXT_BEIGE.r, TEXT_BEIGE.g, TEXT_BEIGE.b, 0.6)
	bs_normal.corner_radius_top_left      = 5
	bs_normal.corner_radius_top_right     = 5
	bs_normal.corner_radius_bottom_left   = 5
	bs_normal.corner_radius_bottom_right  = 5
	bs_normal.content_margin_left         = 12.0
	bs_normal.content_margin_right        = 12.0
	bs_normal.content_margin_top          = 8.0
	bs_normal.content_margin_bottom       = 8.0

	var bs_hover := StyleBoxFlat.new()
	bs_hover.bg_color                     = Color(0.16, 0.28, 0.28, 0.98)
	bs_hover.set_border_width_all(1)
	bs_hover.border_color                 = Color(TEXT_BEIGE.r, TEXT_BEIGE.g, TEXT_BEIGE.b, 1.0)
	bs_hover.corner_radius_top_left       = 5
	bs_hover.corner_radius_top_right      = 5
	bs_hover.corner_radius_bottom_left    = 5
	bs_hover.corner_radius_bottom_right   = 5
	bs_hover.content_margin_left          = 12.0
	bs_hover.content_margin_right         = 12.0
	bs_hover.content_margin_top           = 8.0
	bs_hover.content_margin_bottom        = 8.0

	back_btn.add_theme_stylebox_override("normal",  bs_normal)
	back_btn.add_theme_stylebox_override("hover",   bs_hover)
	back_btn.add_theme_stylebox_override("pressed", bs_hover)
	back_btn.add_theme_stylebox_override("focus",   bs_normal)
	back_btn.add_theme_color_override("font_color",       TEXT_BEIGE)
	back_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.80))
	back_btn.add_theme_font_size_override("font_size", 15)
	root.add_child(back_btn)


static func _format_pop(pop: int) -> String:
	if pop >= 1_000_000_000:
		return "%.1f Md" % (pop / 1_000_000_000.0)
	elif pop >= 1_000_000:
		return "%.1f M" % (pop / 1_000_000.0)
	elif pop >= 1_000:
		return "%d k" % int(pop / 1000.0)
	return str(pop)
