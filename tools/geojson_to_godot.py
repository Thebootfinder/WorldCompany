#!/usr/bin/env python3
"""
Convert Natural Earth GeoJSON to Godot-compatible JSON.
Downloads ne_110m_admin_0_countries.geojson from Natural Earth GitHub.
Output: data/world_map_data.json

Usage:
    cd tools
    python geojson_to_godot.py
"""

import json
import math
import os
import urllib.request
from pathlib import Path

try:
    from shapely.geometry import Polygon as ShapelyPolygon
    HAS_SHAPELY = True
except ImportError:
    HAS_SHAPELY = False

GEOJSON_URL = (
    "https://raw.githubusercontent.com/nvkelso/natural-earth-vector"
    "/master/geojson/ne_50m_admin_0_map_units.geojson"
)
TOOLS_DIR = Path(__file__).parent
DATA_DIR = TOOLS_DIR.parent / "data"
CACHE_FILE = TOOLS_DIR / "ne_50m_admin_0_map_units.geojson"
OUTPUT_FILE = DATA_DIR / "world_map_data.json"

# Natural Earth continent name → display name (None = skip)
CONTINENT_MAP: dict[str, str | None] = {
    "Africa": "Africa",
    "Antarctica": "Antarctica",
    "Asia": "Asia",
    "Europe": "Europe",
    "North America": "North America",
    "Oceania": "Oceania",
    "Seven seas (open ocean)": None,
    "South America": "South America",
}

# Known centroids (lon, lat) used for globe animation target
CONTINENT_CENTROIDS: dict[str, list[float]] = {
    "Africa": [20.0, 0.0],
    "Antarctica": [0.0, -80.0],
    "Asia": [90.0, 35.0],
    "Europe": [15.0, 52.0],
    "North America": [-100.0, 45.0],
    "Oceania": [140.0, -25.0],
    "South America": [-58.0, -15.0],
}

# Minimum polygon area (in lon/lat square degrees) to keep a polygon.
# Filters out tiny islands that clutter the 110m dataset.
MIN_POLYGON_AREA = 0.15


def download_geojson() -> None:
    if CACHE_FILE.exists():
        print(f"  Using cached: {CACHE_FILE.name}")
        return
    print(f"  Downloading from Natural Earth GitHub...")
    urllib.request.urlretrieve(GEOJSON_URL, CACHE_FILE)
    print(f"  Saved to: {CACHE_FILE}")


def polygon_area(coords: list[list[float]]) -> float:
    """Shoelace formula for polygon area in lon/lat space."""
    n = len(coords)
    if n < 3:
        return 0.0
    area = 0.0
    for i in range(n):
        j = (i + 1) % n
        area += coords[i][0] * coords[j][1]
        area -= coords[j][0] * coords[i][1]
    return abs(area) / 2.0


def polygon_centroid(coords: list[list[float]]) -> list[float]:
    """Centroid of the bounding box of a polygon."""
    lons = [c[0] for c in coords]
    lats = [c[1] for c in coords]
    return [
        (min(lons) + max(lons)) / 2.0,
        (min(lats) + max(lats)) / 2.0,
    ]


def simplify_polygon(coords: list[list[float]], tolerance: float) -> list[list[float]]:
    """Simplify a polygon ring.

    Uses shapely.simplify(preserve_topology=True) when available — guarantees
    a valid (non-self-intersecting) result even on complex coastlines like the
    USA Gulf Coast.  Falls back to RDP at reduced tolerance when shapely is
    absent.
    """
    if HAS_SHAPELY:
        try:
            shp = ShapelyPolygon(coords)
            if not shp.is_valid:
                shp = shp.buffer(0)   # auto-repair
            simplified = shp.simplify(tolerance, preserve_topology=True)
            if simplified.is_empty or not simplified.is_valid:
                return coords
            result = [list(p) for p in simplified.exterior.coords[:-1]]  # drop closing duplicate
            return result if len(result) >= 3 else coords
        except Exception:
            pass
    # Fallback: custom RDP at lower tolerance to reduce self-intersection risk
    return simplify_rdp(coords, tolerance=min(tolerance, 0.08))


def simplify_rdp(
    coords: list[list[float]], tolerance: float
) -> list[list[float]]:
    """Ramer-Douglas-Peucker simplification."""
    if len(coords) < 3:
        return coords

    def point_line_dist(p, a, b):
        ax, ay = a
        bx, by = b
        px, py = p
        dx, dy = bx - ax, by - ay
        if dx == 0 and dy == 0:
            return math.hypot(px - ax, py - ay)
        t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
        t = max(0.0, min(1.0, t))
        return math.hypot(px - (ax + t * dx), py - (ay + t * dy))

    def rdp(pts, eps):
        if len(pts) < 3:
            return pts
        dmax = 0.0
        idx = 0
        for i in range(1, len(pts) - 1):
            d = point_line_dist(pts[i], pts[0], pts[-1])
            if d > dmax:
                dmax = d
                idx = i
        if dmax >= eps:
            left = rdp(pts[: idx + 1], eps)
            right = rdp(pts[idx:], eps)
            return left[:-1] + right
        return [pts[0], pts[-1]]

    result = rdp(coords, tolerance)
    return result if len(result) >= 3 else coords


def process_feature(feature: dict) -> dict | None:
    """Legacy single-feature processor (kept for reference, not used by main)."""
    props = feature.get("properties", {})
    continent_raw = props.get("CONTINENT", "")
    continent = CONTINENT_MAP.get(continent_raw)
    if continent is None:
        return None

    name = props.get("NAME", props.get("ADMIN", "Unknown"))
    geometry = feature.get("geometry", {})
    geo_type = geometry.get("type", "")

    raw_polys: list[list[list[float]]] = []
    if geo_type == "Polygon":
        raw_polys.append(geometry["coordinates"][0])
    elif geo_type == "MultiPolygon":
        for poly in geometry["coordinates"]:
            raw_polys.append(poly[0])

    polygons: list[list[list[float]]] = []
    for raw in raw_polys:
        if polygon_area(raw) < MIN_POLYGON_AREA:
            continue
        simplified = simplify_polygon(raw, tolerance=0.05)
        if len(simplified) >= 3:
            polygons.append([[round(c[0], 4), round(c[1], 4)] for c in simplified])

    if not polygons:
        return None

    largest = max(polygons, key=len)
    centroid = polygon_centroid(largest)

    return {
        "name": name,
        "continent": continent,
        "capital": props.get("CAPITAL", "") or "",
        "population": int(props.get("POP_EST", 0) or 0),
        "iso_a2": props.get("ISO_A2", "") or "",
        "subregion": props.get("SUBREGION", "") or "",
        "polygons": polygons,
        "centroid": [round(centroid[0], 2), round(centroid[1], 2)],
    }


def _merge_group(sovereignt: str, features: list[dict]) -> dict | None:
    """Merge all map-unit features of one sovereign country into a single entry.

    Each polygon gets its unit name stored in ``polygon_names`` so the Godot
    client can display e.g. "France (Corse)" when the user clicks on Corsica.
    """
    # Prefer the feature flagged as the sovereign / main country body
    main_feat = next(
        (f for f in features
         if f.get("properties", {}).get("TYPE", "") in ("Sovereign country", "Country")),
        features[0],
    )
    main_props = main_feat.get("properties", {})

    # Continent comes from the main feature; fall back to any valid continent in the group
    continent = CONTINENT_MAP.get(main_props.get("CONTINENT", ""))
    if continent is None:
        continent = next(
            (CONTINENT_MAP[f.get("properties", {}).get("CONTINENT", "")]
             for f in features
             if CONTINENT_MAP.get(f.get("properties", {}).get("CONTINENT", "")) is not None),
            None,
        )
    if continent is None:
        return None

    all_polygons: list[list[list[float]]] = []
    all_names: list[str] = []

    for feat in features:
        props = feat.get("properties", {})
        unit_name: str = props.get("NAME") or props.get("GEOUNIT") or sovereignt
        geometry = feat.get("geometry", {})
        geo_type = geometry.get("type", "")

        raw_polys: list[list[list[float]]] = []
        if geo_type == "Polygon":
            raw_polys.append(geometry["coordinates"][0])
        elif geo_type == "MultiPolygon":
            for poly in geometry["coordinates"]:
                raw_polys.append(poly[0])

        for raw in raw_polys:
            if polygon_area(raw) < MIN_POLYGON_AREA:
                continue
            simplified = simplify_polygon(raw, tolerance=0.05)
            if len(simplified) >= 3:
                rounded = [[round(c[0], 4), round(c[1], 4)] for c in simplified]
                all_polygons.append(rounded)
                all_names.append(unit_name)

    if not all_polygons:
        return None

    largest = max(all_polygons, key=len)
    centroid = polygon_centroid(largest)

    return {
        "name": sovereignt,
        "continent": continent,
        "capital": main_props.get("CAPITAL", "") or "",
        "population": int(main_props.get("POP_EST", 0) or 0),
        "iso_a2": main_props.get("ISO_A2", "") or "",
        "subregion": main_props.get("SUBREGION", "") or "",
        "polygons": all_polygons,
        "polygon_names": all_names,
        "centroid": [round(centroid[0], 2), round(centroid[1], 2)],
    }


def process_features(geojson_features: list[dict]) -> list[dict]:
    """Group map-unit features by SOVEREIGNT and build country entries."""
    from collections import defaultdict

    groups: dict[str, list[dict]] = defaultdict(list)
    for feature in geojson_features:
        props = feature.get("properties", {})
        # Skip features with no valid continent (open ocean, unclassified)
        continent_raw = props.get("CONTINENT", "")
        if CONTINENT_MAP.get(continent_raw) is None:
            continue
        sovereignt = props.get("SOVEREIGNT") or props.get("ADMIN") or "Unknown"
        groups[sovereignt].append(feature)

    countries: list[dict] = []
    for sovereignt, feats in groups.items():
        entry = _merge_group(sovereignt, feats)
        if entry:
            countries.append(entry)

    return countries


def main() -> None:
    print("=== GeoJSON → Godot Converter ===")
    DATA_DIR.mkdir(parents=True, exist_ok=True)

    download_geojson()

    print("  Parsing features...")
    with open(CACHE_FILE, encoding="utf-8") as f:
        geojson = json.load(f)

    countries = process_features(geojson.get("features", []))

    # Build continent index
    continent_map: dict[str, dict] = {}
    for c in countries:
        cont = c["continent"]
        if cont not in continent_map:
            continent_map[cont] = {
                "name": cont,
                "countries": [],
                "centroid": CONTINENT_CENTROIDS.get(cont, [0.0, 0.0]),
            }
        continent_map[cont]["countries"].append(c["name"])

    output = {
        "countries": countries,
        "continents": list(continent_map.values()),
    }

    with open(OUTPUT_FILE, "w", encoding="utf-8") as f:
        json.dump(output, f, separators=(",", ":"))

    total_pts = sum(sum(len(p) for p in c["polygons"]) for c in countries)
    size_kb = OUTPUT_FILE.stat().st_size / 1024
    print(f"  Countries  : {len(countries)}")
    print(f"  Continents : {len(continent_map)}")
    print(f"  Total pts  : {total_pts}")
    print(f"  Output     : {OUTPUT_FILE}  ({size_kb:.1f} KB)")
    print("Done.")


if __name__ == "__main__":
    main()
