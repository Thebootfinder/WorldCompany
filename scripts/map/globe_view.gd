## Vue globe — affiche tous les pays via projection orthographique.
## Gère le hover (continent) et le clic (zoom vers continent).
## Le centre du globe (center_lon, center_lat) est animable.
class_name GlobeView
extends Node2D

signal region_hovered(continent_name: String)
signal region_unhovered()
signal continent_clicked(continent_name: String)
signal country_double_clicked(country_name: String)

const COLOR_LAND_DEFAULT := Color(0.831, 0.773, 0.663, 1.0)  # #D4C5A9
const COLOR_LAND_HOVER   := Color(0.900, 0.850, 0.760, 1.0)
const COLOR_BORDER       := Color(0.580, 0.530, 0.450, 0.9)
const BORDER_WIDTH       := 0.8
## Tint blanc appliqué comme overlay séparé sur le pays survolé.
## Découple le hover du batch principal → zéro rebuild de batch au hover.
const HOVER_OVERLAY      := Color(1.0, 1.0, 1.0, 0.22)

const OCEAN_COLOR := Color(0.178, 0.290, 0.290, 1.0)  # #2D4A4A
const GLOBE_RADIUS_DEFAULT := 480.0
const OCEAN_SEGMENTS := 128

## Centre de la projection orthographique (en degrés).
var center_lon: float = 10.0
var center_lat: float = 20.0
var globe_radius: float = GLOBE_RADIUS_DEFAULT

var _countries_data: Array = []
var _polygon_entries: Array = []
var _hovered_country: String = ""  ## pays actuellement sous le curseur

## Cercle horizon mis en cache (même polygone que l'océan) — utilisé pour clipper
## les polygones auto-intersectants lors de la reprojection.
var _horizon_polygon: PackedVector2Array = PackedVector2Array()

## Drapeau de reprojection : garantit qu'on n'appelle _reproject() qu'UNE FOIS par frame,
## peu importe combien de systèmes (drag, inertie, zoom) l'ont demandé.
var _reproject_pending: bool = false

## Drapeau hover : quand seulement la couleur hover change (sans reprojection),
## reconstruit le batch + redraw sans passer par _reproject().
var _hover_dirty: bool = false

## Paramètres utilisateur exposés (modifiables depuis le menu Paramètres).
var show_borders: bool         = true   ## afficher/masquer les contours des pays
var drag_speed_multiplier: float = 1.0  ## multiplicateur vitesse de rotation drag

## Références directes à TOUS les polygon entries du pays survolé (null si aucun).
## Un pays multi-polygones (France = métropole + Corse + DOM) a plusieurs entries.
## Itérer dans _draw() pour couvrir tous les fragments — évite le bug «Corse invisible».
var _hovered_entries: Array = []

## Worker thread : la reprojection tourne hors du main thread.
## Le main thread rend le dernier batch valide pendant que le worker calcule.
var _worker_thread: Thread = Thread.new()
var _worker_pending: bool  = false  ## nouvelle demande arrivée pendant que le worker tourne

## Mesh GPU persistant pour le fill — données uploadées UNE fois par reproject (worker),
## puis rendues chaque frame sans aucun transfert CPU→GPU supplémentaire.
## canvas_item_add_mesh() coûte ~µs vs ~8 ms pour canvas_item_add_triangle_array.
var _fill_mesh_rid:    RID   ## maillage triangles fill pays
var _fill_has_surface: bool = false  ## garde contre empty-mesh (_texture_2d_update)
## Bordures via draw_multiline : PRIMITIVE_LINES 2D n'est pas stable en Forward Plus.
var _border_lines: PackedVector2Array = PackedVector2Array()

## Interactivité : false pendant les animations contrôlées par MapManager.
var interactive: bool = true

# ── Navigation drag / inertie / auto-rotation ─────────────────────────────────
const DRAG_INERTIA         := 0.88    ## facteur de freinage par frame
const AUTO_ROTATE_SPEED    := 3.5     ## degrés/seconde rotation idle
const DRAG_CLICK_THRESHOLD := 6.0     ## pixels — en-dessous = clic (pas drag)

var _dragging: bool         = false
var _drag_start_pos: Vector2 = Vector2.ZERO
var _last_drag_pos: Vector2  = Vector2.ZERO
var _drag_velocity: Vector2  = Vector2.ZERO   ## degrés lon/lat accumulés par frame

## Double-clic : deux clics sur le même pays dans la fenêtre DOUBLE_CLICK_MS.
const DOUBLE_CLICK_MS  := 400
var _last_click_msec:    int    = 0
var _last_click_country: String = ""

## Référence au Polygon2D défini dans world_map.tscn (enfant de GlobeView).
@onready var _ocean_circle: Polygon2D = $OceanCircle


func _ready() -> void:
	_rebuild_ocean_polygon()
	## Créer les RIDs de mesh persistants sur le GPU.
	## Les données seront uploadées dans _apply_reproject_results, pas dans _draw().
	_fill_mesh_rid = RenderingServer.mesh_create()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		## Attendre le worker AVANT de libérer _polygon_entries et le mesh GPU.
		## Sans cette attente : double-clic → change_scene → PREDELETE pendant que
		## le worker accède à _polygon_entries[i] → crash "Out of bounds".
		if _worker_thread.is_started():
			_worker_thread.wait_to_finish()
		if _fill_mesh_rid.is_valid(): RenderingServer.free_rid(_fill_mesh_rid)


## Charge les données géographiques. Les polygones sont dessinés directement par GlobeView.
func load_data(countries: Array, _continents: Array) -> void:
	## Attendre la fin du worker si un calcul est en cours (race condition évitée).
	if _worker_thread.is_alive():
		_worker_thread.wait_to_finish()
	_hovered_entries.clear()
	_polygon_entries.clear()
	_countries_data = countries
	for country in countries:
		var country_poly_names: Array = country.get("polygon_names", [])
		var poly_idx: int = 0
		for poly_lonlat_raw in country.polygons:
			var poly_name: String = country_poly_names[poly_idx] \
					if poly_idx < country_poly_names.size() else country.name
			poly_idx += 1
			var lonlat: PackedVector2Array = _to_packed(poly_lonlat_raw)
			## Centroïde per-polygone (moyenne lon/lat) pour le rejet rapide dans _reproject()
			var cent := Vector2.ZERO
			for pt: Vector2 in lonlat:
				cent += pt
			if lonlat.size() > 0:
				cent /= float(lonlat.size())
			## Pré-calcule sin/cos latitude et lon en radians UNE FOIS pour toute la vie du node.
			## Économise 2 appels trig + 2 multiplications par point à chaque frame de reprojection.
			## Gain estimé : ~4 ms / frame pendant les drags (24 846 pts × 2 trig évités).
			var n_pts: int = lonlat.size()
			var lat_sins := PackedFloat32Array(); lat_sins.resize(n_pts)
			var lat_coss := PackedFloat32Array(); lat_coss.resize(n_pts)
			var lon_rads := PackedFloat32Array(); lon_rads.resize(n_pts)
			for j in n_pts:
				var lon_r: float = lonlat[j].x * MapProjection.DEG2RAD
				var lat_r: float = lonlat[j].y * MapProjection.DEG2RAD
				lat_sins[j] = sin(lat_r)
				lat_coss[j] = cos(lat_r)
				lon_rads[j] = lon_r
			## Centroïde pré-trig : évite 2 trig par polygone par frame dans le worker.
			var cent_lat_r: float = cent.y * MapProjection.DEG2RAD
			var cent_lon_r: float = cent.x * MapProjection.DEG2RAD
			var s_clat: float = sin(cent_lat_r)
			var c_clat: float = cos(cent_lat_r)
			## Rayon angulaire du polygone : max distance angulaire centroïde → sommets.
			## cull_cos = -sin(rayon + marge) : le polygone est GARANTIT invisible quand
			## cos_c < cull_cos. Remplace le seuil plat -0.2 → culling ~2× plus efficace.
			## Petites îles (0.01 rad) : cull_cos ≈ -0.06  (au lieu de -0.2).
			## Grande Russie (0.4 rad)  : cull_cos ≈ -0.44 (au lieu de -0.2, plus sûr).
			var max_ang_rad := 0.0
			for j in n_pts:
				var dot: float = clampf(s_clat * lat_sins[j] + c_clat * lat_coss[j] * cos(lon_rads[j] - cent_lon_r), -1.0, 1.0)
				var ang: float = acos(dot)
				if ang > max_ang_rad:
					max_ang_rad = ang
			var cull_cos: float = -sin(max_ang_rad + 0.05)  ## marge 0.05 rad (~3°)
			_polygon_entries.append({
				"country_name":   country.name,
				"continent_name": country.continent,
				"polygon_name":   poly_name,
				"polygon_raw":    poly_lonlat_raw,
				"lonlat":         lonlat,
				"centroid":       cent,
				"lat_sins":       lat_sins,
				"lat_coss":       lat_coss,
				"lon_rads":       lon_rads,
				"cent_sin_lat":   s_clat,
				"cent_cos_lat":   c_clat,
				"cent_lon_rad":   cent_lon_r,
				"cull_cos":       cull_cos,
				"screen_points":  PackedVector2Array(),
				"tri_indices":    PackedInt32Array(),
				"drawable":       false,
				"is_hovered":     false,
			})
	_reproject()


## Met à jour le centre du globe — reprojection différée à la prochaine frame.
func set_globe_center(lon: float, lat: float) -> void:
	center_lon = lon
	center_lat = lat
	_reproject_pending = true


func set_globe_radius(r: float) -> void:
	globe_radius = r
	_rebuild_ocean_polygon()
	_reproject_pending = true


# ── Rendu ──────────────────────────────────────────────────────────────────────

## Lance la reprojection sur un worker thread pour libérer le main thread.
## Si un worker tourne déjà, mémorise la demande → relancé automatiquement.
func _reproject() -> void:
	if _worker_thread.is_alive():
		_worker_pending = true
		return
	if _worker_thread.is_started():
		_worker_thread.wait_to_finish()
	var snap_lon     := center_lon
	var snap_lat     := center_lat
	var snap_radius  := globe_radius
	var snap_horizon := _horizon_polygon  ## copie CoW — thread-safe
	_worker_thread.start(
		func(): _do_reproject_async(snap_lon, snap_lat, snap_radius, snap_horizon)
	)


## Worker : s'exécute sur un thread séparé.
## LIT uniquement entry.lonlat/centroid/screen_points/tri_indices/drawable
## (immutables ou cohérents tant que _apply_reproject_results n'a pas tourné).
## ÉCRIT dans des tableaux locaux, jamais dans _polygon_entries ni les vars GPU.
func _do_reproject_async(lon: float, lat: float, radius: float, horizon_poly: PackedVector2Array) -> void:
	var lon0_rad: float = lon * MapProjection.DEG2RAD
	var lat0_rad: float = lat * MapProjection.DEG2RAD
	var sin_lat0: float = sin(lat0_rad)
	var cos_lat0: float = cos(lat0_rad)
	var n := _polygon_entries.size()

	var r_pts:  Array = []; r_pts.resize(n)
	var r_tris: Array = []; r_tris.resize(n)
	var r_draw: Array = []; r_draw.resize(n)

	for i in n:
		var entry = _polygon_entries[i]
		var cent_sl: float = entry.cent_sin_lat
		var cent_cl: float = entry.cent_cos_lat
		var cent_lr: float = entry.cent_lon_rad
		var cull_dot: float = sin_lat0 * cent_sl + cos_lat0 * cent_cl * cos(cent_lr - lon0_rad)
		if cull_dot < entry.cull_cos:  ## culling per-polygone (~2× plus efficace que -0.2 fixe)
			r_pts[i]  = PackedVector2Array()
			r_tris[i] = PackedInt32Array()
			r_draw[i] = false
			continue

		var lat_sins: PackedFloat32Array = entry.lat_sins
		var lat_coss: PackedFloat32Array = entry.lat_coss
		var lon_rads: PackedFloat32Array = entry.lon_rads
		var pts: PackedVector2Array = MapProjection.project_polygon_precomp(
			entry.lonlat, lat_sins, lat_coss, lon_rads,
			sin_lat0, cos_lat0, lon0_rad, lon, lat, radius
		)
		if pts.size() < 3:
			r_pts[i] = PackedVector2Array(); r_tris[i] = PackedInt32Array(); r_draw[i] = false
			continue

		if pts.size() == entry.lonlat.size():
			## Chemin rapide : topologie inchangée → réutilise tri_indices cachés
			if entry.screen_points.size() == entry.lonlat.size() and entry.drawable:
				r_pts[i] = pts; r_tris[i] = entry.tri_indices; r_draw[i] = true
				continue
			if _polygon_area_ok(pts):
				var tris := Geometry2D.triangulate_polygon(pts)
				if not tris.is_empty():
					r_pts[i] = pts; r_tris[i] = tris; r_draw[i] = true
					continue
			r_pts[i] = PackedVector2Array(); r_tris[i] = PackedInt32Array(); r_draw[i] = false
			continue

		if not _polygon_area_ok(pts):
			r_pts[i] = PackedVector2Array(); r_tris[i] = PackedInt32Array(); r_draw[i] = false
			continue
		## Arc inséré (topologie changée) → toujours clipper à l'horizon avant triangulation.
		## Évite les triangles «hors-eau» causés par la triangulation du polygone non-clippé
		## (artefact visible sur l'Italie, la côte dalmate, etc. au bord de l'horizon).
		if horizon_poly.size() >= 3:
			var pieces: Array = Geometry2D.intersect_polygons(pts, horizon_poly)
			## Choisir le fragment de plus grande AIRE (pas de vertex count) :
			## intersect_polygons peut renvoyer de petits artefacts avec beaucoup de sommets
			## d'arc horizon — l'aire est la métrique fiable pour identifier la vraie terre.
			var best := PackedVector2Array()
			var best_area: float = 0.0
			for piece: PackedVector2Array in pieces:
				if piece.size() < 3:
					continue
				var a: float = 0.0
				var pn := piece.size()
				for pi in pn:
					var pj: int = (pi + 1) % pn
					a += piece[pi].x * piece[pj].y - piece[pj].x * piece[pi].y
				a = absf(a) * 0.5
				if a > best_area:
					best_area = a
					best = piece
			if best.size() >= 3 and _polygon_area_ok(best):
				var clip_tris := Geometry2D.triangulate_polygon(best)
				if not clip_tris.is_empty():
					r_pts[i] = best; r_tris[i] = clip_tris; r_draw[i] = true
					continue
		r_pts[i] = PackedVector2Array(); r_tris[i] = PackedInt32Array(); r_draw[i] = false

	## ── Construction du batch GPU entièrement sur le worker ──────────────────
	## Élimine _rebuild_batch_arrays() du main thread (était 13 % du frame time).
	var total_verts := 0
	var total_tris  := 0
	for i in n:
		if r_draw[i]:
			total_verts += (r_pts[i] as PackedVector2Array).size()
			total_tris  += (r_tris[i] as PackedInt32Array).size()

	var new_verts   := PackedVector2Array()
	var new_indices := PackedInt32Array()
	var new_borders := PackedVector2Array()
	## Pas de new_colors : la couleur uniforme COLOR_LAND_DEFAULT est passée en modulate
	## lors de canvas_item_add_mesh() — élimine 24k×16 octets = 384 Ko de copie par reproject.
	new_indices.resize(total_tris)
	new_borders.resize(2 * total_verts)

	var v_off := 0
	var t_off := 0
	var b_off := 0
	## Seuil pour détecter les segments d'arc horizon dans le polygone clippé.
	## Les points insérés par intersect_polygons le long de l'horizon ont length ≈ radius.
	## On filtre les segments où LES DEUX extrémités sont sur l'horizon → élimine les
	## fausses bordures qui forment des arcs visibles (artefact «frontière dans l'eau»).
	var r_sq:    float = radius * radius
	var arc_tol: float = radius * 3.0  ## |len² - r²| < 3r ⟺ |len - r| < ~1.5 px
	for i in n:
		if not r_draw[i]:
			continue
		var pts2:  PackedVector2Array = r_pts[i]
		var tris2: PackedInt32Array   = r_tris[i]
		var nv := pts2.size()
		var nt := tris2.size()
		new_verts.append_array(pts2)
		for k in nt:
			new_indices[t_off + k] = tris2[k] + v_off
		for m in nv - 1:
			if absf(pts2[m].length_squared() - r_sq) < arc_tol \
					and absf(pts2[m + 1].length_squared() - r_sq) < arc_tol:
				continue  ## arc segment le long de l'horizon — pas une vraie frontière
			new_borders[b_off]     = pts2[m]
			new_borders[b_off + 1] = pts2[m + 1]
			b_off += 2
		if not (absf(pts2[nv - 1].length_squared() - r_sq) < arc_tol \
				and absf(pts2[0].length_squared() - r_sq) < arc_tol):
			new_borders[b_off]     = pts2[nv - 1]
			new_borders[b_off + 1] = pts2[0]
			b_off += 2
		v_off += nv
		t_off += nt
	if b_off < new_borders.size():
		new_borders.resize(b_off)

	call_deferred("_apply_reproject_results", {
		"pts":     r_pts,
		"tris":    r_tris,
		"draw":    r_draw,
		"verts":   new_verts,
		"indices": new_indices,
		"borders": new_borders,
	})


## Appliqué sur le main thread via call_deferred après que le worker a terminé.
## Met à jour _polygon_entries + swap atomic des tableaux GPU pré-construits.
func _apply_reproject_results(result: Dictionary) -> void:
	if _worker_thread.is_started():
		_worker_thread.wait_to_finish()  ## instant — le worker a fini avant call_deferred
	var r_pts:  Array = result.pts
	var r_tris: Array = result.tris
	var r_draw: Array = result.draw
	for i in _polygon_entries.size():
		_polygon_entries[i].screen_points = r_pts[i]
		_polygon_entries[i].tri_indices   = r_tris[i]
		_polygon_entries[i].drawable      = r_draw[i]
	## Upload mesh GPU — UNE fois par reproject.
	## Entre deux reprojections, le GPU rend le même mesh sans aucun travail CPU.
	var fill_arrays: Array = []
	fill_arrays.resize(Mesh.ARRAY_MAX)
	fill_arrays[Mesh.ARRAY_VERTEX] = result.verts
	fill_arrays[Mesh.ARRAY_INDEX]  = result.indices
	RenderingServer.mesh_clear(_fill_mesh_rid)
	if (result.verts as PackedVector2Array).size() >= 3 \
			and (result.indices as PackedInt32Array).size() >= 3:
		RenderingServer.mesh_add_surface_from_arrays(
			_fill_mesh_rid, RenderingServer.PRIMITIVE_TRIANGLES, fill_arrays
		)
		_fill_has_surface = true
	else:
		_fill_has_surface = false  ## mesh vide/invalide — évite _texture_2d_update (image null)
	## Bordures : swap O(1) — draw_multiline reste plus fiable en 2D Forward Plus
	## que PRIMITIVE_LINES via canvas_item_add_mesh.
	_border_lines = result.borders
	queue_redraw()
	if _worker_pending:
		_worker_pending = false
		_reproject()


## Rejet rapide O(n) par la formule de Shoelace (aire signée ≠ 0).
static func _polygon_area_ok(pts: PackedVector2Array) -> bool:
	var area: float = 0.0
	var n := pts.size()
	for i in range(n):
		var j := (i + 1) % n
		area += pts[i].x * pts[j].y - pts[j].x * pts[i].y
	return absf(area) > 0.5



## Dessin : fill + contours via mesh GPU persistant — canvas_item_add_mesh() = référence ~µs,
## aucun transfert de données CPU→GPU par frame entre les reprojections.
## Seul l'overlay hover utilise draw_colored_polygon (petit, négligeable).
func _draw() -> void:
	## Fill pays : mesh persistant GPU — aucune copie de données par frame.
	## Garde _fill_has_surface : évite canvas_item_add_mesh avec mesh vide
	## (déclencherait _texture_2d_update avec image null — erreur C++ Godot).
	if _fill_has_surface:
		RenderingServer.canvas_item_add_mesh(
			get_canvas_item(), _fill_mesh_rid, Transform2D.IDENTITY, COLOR_LAND_DEFAULT
		)
	## Contours : draw_multiline — robuste en Forward Plus 2D, antialiasing off.
	if show_borders and _border_lines.size() > 0:
		draw_multiline(_border_lines, COLOR_BORDER, BORDER_WIDTH, false)
	## Overlay hover : dessiné EN DERNIER (always on top).
	## Boucle sur TOUS les polygones du pays survolé (France = métropole + Corse + DOM).
	for _he in _hovered_entries:
		if _he.drawable:
			var h_pts: PackedVector2Array = _he.screen_points
			if h_pts.size() >= 3:
				draw_colored_polygon(h_pts, HOVER_OVERLAY)


func _rebuild_ocean_polygon() -> void:
	if not is_instance_valid(_ocean_circle):
		return
	var pts := PackedVector2Array()
	for i in range(OCEAN_SEGMENTS):
		var angle := TAU * float(i) / float(OCEAN_SEGMENTS)
		pts.append(Vector2(cos(angle), sin(angle)) * globe_radius)
	_ocean_circle.polygon = pts
	_horizon_polygon = pts  ## horizon circle for intersect_polygons clipping in worker


# ── Mode continent focalisé ───────────────────────────────────────────────────

## Gardé pour compatibilité avec map_manager (no-op dans la vue simplifiée).
func focus_continent(_name: String) -> void: pass
func unfocus() -> void:                       pass


# ── Mise à jour (inertie) ──────────────────────────────────────────────────────────

func _process(_delta: float) -> void:
	if not visible:
		return
	# Inertie (uniquement hors drag et si le globe est interactif)
	if not _dragging and interactive:
		if _drag_velocity.length_squared() > 0.01:  ## seuil relevé : arrête l'inertie plus tôt (gain ~50 frames de reprojection inutile après un drag)
			_drag_velocity *= DRAG_INERTIA
			center_lon += _drag_velocity.x
			center_lat  = clampf(center_lat + _drag_velocity.y, -85.0, 85.0)
			_reproject_pending = true
	# Un seul redraw par frame — reproject inclut déjà la reconstruction du batch
	if _reproject_pending:
		_reproject_pending = false
		_hover_dirty = false  ## reproject reconstruit le batch avec l'état hover courant
		_reproject()
	elif _hover_dirty:
		## Hover changé sans reprojection → pas de rebuild batch (overlay dans _draw)
		_hover_dirty = false
		queue_redraw()


# ── Interaction ────────────────────────────────────────────────────────────────

func _input(event: InputEvent) -> void:
	if not visible:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_dragging       = interactive
			_drag_start_pos = get_local_mouse_position()
			_last_drag_pos  = _drag_start_pos
			_drag_velocity  = Vector2.ZERO
		else:
			if _dragging:
				_dragging = false
				var drag_dist := (_last_drag_pos - _drag_start_pos).length()
				if drag_dist < DRAG_CLICK_THRESHOLD:
					_handle_click(get_local_mouse_position())
				## Efface le hover après drag — différé dans _process() via _hover_dirty
				_hovered_country = ""
				_hovered_entries.clear()
				for entry in _polygon_entries:
					entry.is_hovered = false
				_hover_dirty = true
		return

	if event is InputEventMouseMotion:
		var mp := get_local_mouse_position()
		if _dragging:
			var delta_px   := mp - _last_drag_pos
			_last_drag_pos  = mp
			var sensitivity := (100.0 / globe_radius) * drag_speed_multiplier  ## degrés par pixel
			_drag_velocity  = Vector2(-delta_px.x * sensitivity, delta_px.y * sensitivity)
			center_lon     += _drag_velocity.x
			center_lat      = clampf(center_lat + _drag_velocity.y, -85.0, 85.0)
			_reproject_pending = true  ## différé — consommé une seule fois dans _process()
		else:
			_handle_hover(mp)


func _handle_hover(mouse_pos: Vector2) -> void:
	var hit: Dictionary = _region_at(mouse_pos)
	var country: String = hit.get("country_name", "")
	if country == _hovered_country:
		return
	_hovered_country = country
	_hovered_entries.clear()
	for entry in _polygon_entries:
		var h: bool = (entry.country_name == country and not country.is_empty())
		entry.is_hovered = h
		if h:
			_hovered_entries.append(entry)  ## collecte TOUS les polygones du pays
	_hover_dirty = true  ## consolidé dans _process() — évite le double draw
	if country.is_empty():
		region_unhovered.emit()
	else:
		region_hovered.emit(country)


func _handle_click(mouse_pos: Vector2) -> void:
	var hit: Dictionary = _region_at(mouse_pos)
	var country: String = hit.get("country_name", "")
	if not country.is_empty():
		var now := Time.get_ticks_msec()
		if country == _last_click_country and (now - _last_click_msec) < DOUBLE_CLICK_MS:
			## Double-clic détecté → mémorise le polygone exact avant de changer de scène
			_last_click_country = ""
			_last_click_msec    = 0
			GameState.clicked_polygon_raw  = hit.get("polygon_raw", [])
			GameState.clicked_polygon_name = hit.get("polygon_name", "")
			country_double_clicked.emit(country)
		else:
			## Simple clic → panneau info
			_last_click_country = country
			_last_click_msec    = now
			continent_clicked.emit(country)


## Retourne l'entry sous pos (Dictionary), ou {} si aucun.
func _region_at(pos: Vector2) -> Dictionary:
	for entry in _polygon_entries:
		if not entry.drawable:
			continue
		if Geometry2D.is_point_in_polygon(pos, entry.screen_points):
			return entry
	return {}


# ── Helpers ───────────────────────────────────────────────────────────────────

## Convertit [[lon,lat], ...] (Array de Array) en PackedVector2Array.
static func _to_packed(raw: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(raw.size())
	for i in range(raw.size()):
		out[i] = Vector2(raw[i][0], raw[i][1])
	return out
