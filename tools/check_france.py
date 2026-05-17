import json
with open(r'c:/Users/marti/Desktop/WorldCompany/world-company/tools/ne_50m_admin_0_map_units.geojson', encoding='utf-8') as f:
    data = json.load(f)
france_feats = [feat for feat in data['features'] if feat.get('properties', {}).get('SOVEREIGNT') == 'France']
for f in france_feats:
    p = f.get('properties', {})
    geo = f.get('geometry', {})
    gt = geo.get('type', '')
    np = len(geo.get('coordinates', [])) if gt == 'MultiPolygon' else 1
    print("NAME=%r, GEOUNIT=%r, TYPE=%r, geo=%s, n_parts=%d" % (p.get('NAME'), p.get('GEOUNIT'), p.get('TYPE'), gt, np))
