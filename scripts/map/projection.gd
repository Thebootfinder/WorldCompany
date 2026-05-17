## Projection cartographique pour la vue globe (orthographique) et continent (Lambert)
## Nommé MapProjection pour éviter le conflit avec le built-in Godot "Projection".
class_name MapProjection

const DEG2RAD := PI / 180.0


## Orthographic projection: lon/lat (degrees) → screen Vector2.
## Returns Vector2.INF when the point is on the back hemisphere (not visible).
static func orthographic(
		lon_deg: float, lat_deg: float,
		center_lon_deg: float, center_lat_deg: float,
		radius: float
) -> Vector2:
	var lon := lon_deg * DEG2RAD
	var lat := lat_deg * DEG2RAD
	var lon0 := center_lon_deg * DEG2RAD
	var lat0 := center_lat_deg * DEG2RAD

	var cos_c := sin(lat0) * sin(lat) + cos(lat0) * cos(lat) * cos(lon - lon0)
	if cos_c < 0.0:
		return Vector2.INF  # Behind the globe

	var x := radius * cos(lat) * sin(lon - lon0)
	var y := -radius * (cos(lat0) * sin(lat) - sin(lat0) * cos(lat) * cos(lon - lon0))
	return Vector2(x, y)


## cos_c value for a point — used for horizon bisection.
static func cos_c(
		lon_deg: float, lat_deg: float,
		center_lon_deg: float, center_lat_deg: float
) -> float:
	var lon := lon_deg * DEG2RAD
	var lat := lat_deg * DEG2RAD
	var lon0 := center_lon_deg * DEG2RAD
	var lat0 := center_lat_deg * DEG2RAD
	return sin(lat0) * sin(lat) + cos(lat0) * cos(lat) * cos(lon - lon0)


## Binary-search the lon/lat horizon crossing between two points.
## p1 must be visible (cos_c >= 0) and p2 invisible (cos_c < 0), or vice-versa.
static func horizon_crossing(
		lon1: float, lat1: float,
		lon2: float, lat2: float,
		center_lon: float, center_lat: float,
		radius: float,
		iterations: int = 16
) -> Vector2:
	## Pré-calculer les trig du centre UNE FOIS pour les 16 itérations.
	## Avant : cos_c() les recalculait à chaque appel → 16× sin/cos redondants par crossing.
	var lon0     := center_lon * DEG2RAD
	var lat0     := center_lat * DEG2RAD
	var sin_lat0 := sin(lat0)
	var cos_lat0 := cos(lat0)
	var t_lo := 0.0
	var t_hi := 1.0
	for _i in range(iterations):
		var t_mid := (t_lo + t_hi) * 0.5
		var lon_m := lerpf(lon1, lon2, t_mid) * DEG2RAD
		var lat_m := lerpf(lat1, lat2, t_mid) * DEG2RAD
		if sin_lat0 * sin(lat_m) + cos_lat0 * cos(lat_m) * cos(lon_m - lon0) >= 0.0:
			t_lo = t_mid
		else:
			t_hi = t_mid
	var t := (t_lo + t_hi) * 0.5
	var pt := orthographic(
			lerpf(lon1, lon2, t),
			lerpf(lat1, lat2, t),
			center_lon, center_lat, radius
	)
	if pt == Vector2.INF:
		return Vector2.INF
	return pt.normalized() * radius  ## Snap exact sur le cercle horizon

## Version rapide : sin_lat0/cos_lat0/lon0_rad pré-calculés par l'appelant UNE FOIS
## pour tous les polygones d'un frame. Économise 547 × (2 sin + 2 cos) par frame.
## Appelée directement par GlobeView._reproject() pour éviter les recalculs.
static func project_polygon_fast(
		lonlat: PackedVector2Array,
		sin_lat0: float, cos_lat0: float, lon0_rad: float,
		center_lon: float, center_lat: float,
		radius: float
) -> PackedVector2Array:
	var n := lonlat.size()
	if n < 3:
		return PackedVector2Array()

	var sp  := PackedVector2Array()
	sp.resize(n)
	var vis := PackedByteArray()
	vis.resize(n)

	for i in n:
		var lon   := lonlat[i].x * DEG2RAD
		var lat   := lonlat[i].y * DEG2RAD
		var dlon  := lon - lon0_rad
		var s_lat := sin(lat)
		var c_lat := cos(lat)
		var c_dlon: float = cos(dlon)
		var c_c   := sin_lat0 * s_lat + cos_lat0 * c_lat * c_dlon
		if c_c < 0.0:
			vis[i] = 0
		else:
			vis[i] = 1
			sp[i]  = Vector2(
				radius * c_lat * sin(dlon),
				-radius * (cos_lat0 * s_lat - sin_lat0 * c_lat * c_dlon)
			)

	var result           := PackedVector2Array()
	var enter_cross      := Vector2.INF
	var first_exit_cross := Vector2.INF

	for i in n:
		var next_i   := (i + 1) % n
		var cur_vis  := vis[i]      != 0
		var next_vis := vis[next_i] != 0

		if cur_vis:
			result.append(sp[i])

		if cur_vis and not next_vis:
			var cross := horizon_crossing(
					lonlat[i].x, lonlat[i].y, lonlat[next_i].x, lonlat[next_i].y,
					center_lon, center_lat, radius
			)
			if cross != Vector2.INF:
				result.append(cross)
				enter_cross = cross

		elif not cur_vis and next_vis:
			var cross := horizon_crossing(
					lonlat[i].x, lonlat[i].y, lonlat[next_i].x, lonlat[next_i].y,
					center_lon, center_lat, radius
			)
			if cross != Vector2.INF:
				if enter_cross != Vector2.INF:
					_add_horizon_arc(result, enter_cross, cross, radius)
					enter_cross = Vector2.INF
				elif first_exit_cross == Vector2.INF:
					first_exit_cross = cross
				result.append(cross)

	if enter_cross != Vector2.INF and first_exit_cross != Vector2.INF:
		_add_horizon_arc(result, enter_cross, first_exit_cross, radius)

	if result.size() < 3:
		return PackedVector2Array()
	return result


## Version ultra-rapide pour le worker thread : lat_sins/lat_coss/lon_rads pré-calculés
## une seule fois dans load_data(). Économise sin(lat)+cos(lat)+2×DEG2RAD par point par frame.
## c_dlon = cos(dlon) est aussi mis en cache pour éviter le double-appel du path nominal.
## lonlat reste nécessaire uniquement pour horizon_crossing (bisection en degrés).
static func project_polygon_precomp(
		lonlat:   PackedVector2Array,
		lat_sins: PackedFloat32Array,
		lat_coss: PackedFloat32Array,
		lon_rads: PackedFloat32Array,
		sin_lat0: float, cos_lat0: float, lon0_rad: float,
		center_lon: float, center_lat: float,
		radius: float
) -> PackedVector2Array:
	var n := lat_sins.size()
	if n < 3:
		return PackedVector2Array()

	var sp  := PackedVector2Array(); sp.resize(n)
	var vis := PackedByteArray();    vis.resize(n)

	for i in n:
		var s_lat : float = lat_sins[i]
		var c_lat : float = lat_coss[i]
		var dlon  : float = lon_rads[i] - lon0_rad
		var c_dlon: float = cos(dlon)
		var c_c   : float = sin_lat0 * s_lat + cos_lat0 * c_lat * c_dlon
		if c_c < 0.0:
			vis[i] = 0
		else:
			vis[i] = 1
			sp[i]  = Vector2(
				radius * c_lat * sin(dlon),
				-radius * (cos_lat0 * s_lat - sin_lat0 * c_lat * c_dlon)
			)

	var result           := PackedVector2Array()
	var enter_cross      := Vector2.INF
	var first_exit_cross := Vector2.INF

	for i in n:
		var next_i   := (i + 1) % n
		var cur_vis  := vis[i]      != 0
		var next_vis := vis[next_i] != 0

		if cur_vis:
			result.append(sp[i])

		if cur_vis and not next_vis:
			var cross := horizon_crossing(
					lonlat[i].x, lonlat[i].y, lonlat[next_i].x, lonlat[next_i].y,
					center_lon, center_lat, radius
			)
			if cross != Vector2.INF:
				result.append(cross)
				enter_cross = cross

		elif not cur_vis and next_vis:
			var cross := horizon_crossing(
					lonlat[i].x, lonlat[i].y, lonlat[next_i].x, lonlat[next_i].y,
					center_lon, center_lat, radius
			)
			if cross != Vector2.INF:
				if enter_cross != Vector2.INF:
					_add_horizon_arc(result, enter_cross, cross, radius)
					enter_cross = Vector2.INF
				elif first_exit_cross == Vector2.INF:
					first_exit_cross = cross
				result.append(cross)

	if enter_cross != Vector2.INF and first_exit_cross != Vector2.INF:
		_add_horizon_arc(result, enter_cross, first_exit_cross, radius)

	if result.size() < 3:
		return PackedVector2Array()
	return result


## Wrapper de compatibilité — calcule les trig du centre puis délègue à project_polygon_fast.
## Utiliser project_polygon_fast directement quand on projette plusieurs polygones d'affilée.
static func project_polygon(
		lonlat: PackedVector2Array,
		center_lon: float, center_lat: float,
		radius: float
) -> PackedVector2Array:
	var lon0_rad := center_lon * DEG2RAD
	var lat0_rad := center_lat * DEG2RAD
	return project_polygon_fast(
			lonlat, sin(lat0_rad), cos(lat0_rad), lon0_rad,
			center_lon, center_lat, radius
	)


## Ajoute des points d'arc le long du cercle horizon (chemin court entre p1 et p2).
## Corrige l'artefact «corde à travers le globe» des grands polygones (Russie, etc.).
static func _add_horizon_arc(
		result: PackedVector2Array,
		p1: Vector2, p2: Vector2,
		radius: float
) -> void:
	var a1    := atan2(p1.y, p1.x)
	var a2    := atan2(p2.y, p2.x)
	var delta := fmod(a2 - a1, TAU)
	if delta > PI:
		delta -= TAU
	elif delta < -PI:
		delta += TAU
	# ~1 segment tous les 22.5° (qualité sans surcharge)
	var steps := maxi(1, int(ceil(absf(delta) / (PI / 8.0))))
	for k in range(1, steps):
		var t := float(k) / float(steps)
		var a := a1 + delta * t
		result.append(Vector2(cos(a), sin(a)) * radius)

## Lambert Azimuthal Equal-Area projection — used for continent close-up.
## Returns Vector2.INF if the point is antipodal.
static func lambert(
		lon_deg: float, lat_deg: float,
		center_lon_deg: float, center_lat_deg: float,
		scale: float
) -> Vector2:
	var lon := lon_deg * DEG2RAD
	var lat := lat_deg * DEG2RAD
	var lon0 := center_lon_deg * DEG2RAD
	var lat0 := center_lat_deg * DEG2RAD

	var denom := 1.0 + sin(lat0) * sin(lat) + cos(lat0) * cos(lat) * cos(lon - lon0)
	if denom <= 0.001:
		return Vector2.INF  # Antipodal point

	var k := sqrt(2.0 / denom)
	var x := scale * k * cos(lat) * sin(lon - lon0)
	var y := -scale * k * (cos(lat0) * sin(lat) - sin(lat0) * cos(lat) * cos(lon - lon0))
	return Vector2(x, y)


## Project a polygon with Lambert projection, skip invisible points.
static func project_polygon_lambert(
		lonlat: PackedVector2Array,
		center_lon: float, center_lat: float,
		scale: float
) -> PackedVector2Array:
	var result := PackedVector2Array()
	for pt in lonlat:
		var sp := lambert(pt.x, pt.y, center_lon, center_lat, scale)
		if sp != Vector2.INF:
			result.append(sp)
	if result.size() < 3:
		return PackedVector2Array()
	return result


## Compute bounding rect of projected polygons — useful for Camera2D framing.
static func bounding_rect(polygons: Array[PackedVector2Array]) -> Rect2:
	var rect := Rect2()
	var first := true
	for poly in polygons:
		for pt in poly:
			if first:
				rect = Rect2(pt, Vector2.ZERO)
				first = false
			else:
				rect = rect.expand(pt)
	return rect
