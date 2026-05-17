# WorldCompany – Copilot Instructions

## Contexte du projet
Jeu Godot 4.6 (Forward Plus, Jolt Physics, D3D12 sur Windows).
Thème : carte du monde interactive avec navigation par continents puis pays.

## Stack technique
- **Moteur** : Godot 4.6
- **Langage** : GDScript (sauf outils de conversion de données : Python)
- **Physique** : Jolt Physics (3D), CollisionPolygon2D (2D interactions)
- **Rendu cible** : 2D stylisé avec effet de profondeur (shader CanvasItem)

## Conventions de code GDScript
- `snake_case` pour variables et fonctions
- `PascalCase` pour les classes (`class_name`)
- Pas de `var` redondant : utiliser les types explicites quand possible (`var speed: float = 100.0`)
- Signaux déclarés en haut de fichier, avant les variables
- `@onready` pour les références de nœuds
- Séparer la logique (scripts) des données (resources `.tres` / `.res`)

## Architecture de scènes
```
res://
├── scenes/
│   ├── world_map/          # scène principale de la carte
│   ├── regions/            # continent.tscn, country.tscn
│   └── ui/                 # tooltip.tscn, hud.tscn
├── scripts/
│   ├── map/                # camera, map_manager, region
│   └── ui/
├── data/
│   ├── geojson/            # fichiers GeoJSON source
│   └── polygons/           # resources .tres générées
├── shaders/                # .gdshader
├── tools/                  # scripts Python de conversion de données
└── assets/
    └── fonts/
```

## Pièges GDScript connus
- **Inférence de type sur ternaire Dictionary** : `var x := dict.key if cond else dict.key2` retourne `Variant` → GDScript ne peut pas inférer le type. Toujours écrire `var x: String = ...` explicitement.
- **Inférence de type sur accès Dictionary non typé** : `var pts := entry.screen_points` échoue si `entry` est `Variant` (Array non typé). Toujours écrire `var pts: PackedVector2Array = entry.screen_points`. Même chose pour tout accès à une clé de Dictionary : typer explicitement la variable locale. S'applique aussi aux accès via `_hovered_entry` (Variant) : `var h_pts: PackedVector2Array = _hovered_entry.screen_points` — jamais `var h_pts := ...`. Et pour les expressions booléennes sur un Variant : `var h: bool = (entry.country_name == country ...)` — le résultat d'une comparaison sur un Variant ne peut pas être inféré.
- **`for i in n` vs `for i in range(n)`** : dans les boucles internes critiques (batch arrays, triangulation), préférer `for i in n:` — évite la création d'un objet Range par itération.
- **Pause menu pattern** : créer une scène `scenes/ui/pause_menu.tscn` (CanvasLayer layer=50) avec script `class_name PauseMenu`. Dans `_input()` de MapManager, gérer `ui_cancel` AVANT la garde LOADING/ANIMATING. Connecter `pause_menu.resumed` pour réactiver `_globe_view.interactive = true`. Mettre `_globe_view.interactive = false` à l'ouverture du menu. **PIÈGE parse** : un seul caractère manquant (tab à la place de newline entre deux instructions) suffit à déclencher "Could not parse global class" — vérifier `get_errors()` après chaque modification du fichier.
- **Main menu pattern** : créer `scenes/ui/main_menu.tscn` (root `Control`, anchors full rect) + `scripts/ui/main_menu.gd` (`class_name MainMenu extends Control`). Tout est construit en code dans `_ready()` (même pattern que PauseMenu). Changer `run/main_scene` dans `project.godot`. Les boutons "Jouer" appellent `get_tree().change_scene_to_file("res://scenes/world_map.tscn")`. Les paramètres système (fullscreen, window size) sont appliqués directement via `DisplayServer` sans signal (pas de MapManager disponible à ce stade). `PauseMenu._ready()` doit appeler `DisplayServer.window_get_mode()` pour synchro l'état fullscreen hérité du main menu.
- **Settings menu pattern** : le panneau paramètres est construit **en code** dans `PauseMenu._ready()` (pas en .tscn) pour éviter la multiplication de StyleBoxFlat. `PauseMenu` émet `settings_changed(key: String, value: Variant)`. MapManager connecte ce signal et applique les changements : `show_fps` → `_fps_label.visible`, `show_borders` → `_globe_view.show_borders + queue_redraw()`, `fullscreen` → `DisplayServer.window_set_mode()`, `window_size` → `DisplayServer.window_set_size(v) + window_set_position(centered)` (guard : tester `window_get_mode() != FULLSCREEN`), `rotation_speed` → `_globe_view.drag_speed_multiplier`. Boutons : toggle (✓/○ + texte) et cycle (↻/□ + valeur courante). Le bouton taille fenêtre est `disabled = fullscreen`. Détecter la résolution initiale avec `DisplayServer.window_get_size()` dans `_ready()` pour initialiser l'index correct. À la sortie du plein écran, émettre aussi `settings_changed("window_size", ...)` pour restaurer la taille précédente.
- **Arc horizon clipping — wraparound bug** : `project_polygon()` doit tracker `first_exit_cross` (premier EXIT sans ENTER correspondant) et ajouter l'arc de fermeture `enter_cross → first_exit_cross` APRÈS la boucle. Sinon les polygones qui COMMENCENT dans la zone invisible (p0 invisible) n'ont pas leur arc de fermeture et génèrent des formes dégénérées.
- **draw_colored_polygon triangulation spam** : toujours vérifier `Geometry2D.triangulate_polygon(pts).is_empty()` avant d'appeler `draw_colored_polygon` — les polygones dégénérés/auto-intersectants spamment la console et causent du lag.
- **Rendu globe performant** : ne JAMAIS créer un Node2D par polygone. Dessiner TOUS les polygones dans un seul `_draw()` override sur GlobeView. La validité est calculée dans `_reproject()` (une fois par mouvement), jamais dans `_draw()`.
- **Validation polygone — chemin rapide avec sentinelle** (dans `_reproject()`, pas dans `_draw()`) :
  1. `pts.size() == lonlat.size()` → polygone entièrement visible. **MAIS** cela NE garantit PAS la validité (données GeoJSON originales peuvent être dégénérées). Utiliser `entry.screen_points.size() == entry.lonlat.size()` comme sentinelle : si vrai + `drawable` → était valide la frame précédente → sauter la re-validation. Sinon valider UNE FOIS avec Shoelace + `triangulate_polygon`.
  2. Shoelace O(n) : rejeter si aire < 0.5
  3. `Geometry2D.triangulate_polygon(pts).is_empty()` : si non-vide → drawable; sinon passe 4
  4. Si auto-intersectant : `Geometry2D.intersect_polygons(pts, horizon_circle)` pour recadrer, re-triangule
- **PIÈGE fast path** : `pts.size() == lonlat.size()` ≠ polygone valide. Les données source peuvent avoir des polygones dégénérés (co-linéaires, aire ≈ 0) qui passent la projection mais font planter `draw_colored_polygon`. Toujours valider UNE fois avant de marquer `drawable = true`.
- **`_draw()` — éviter les allocations** : NE JAMAIS faire `PackedVector2Array(pts)` + `append(pts[0])` pour fermer un contour dans `_draw()` — c'est 547 allocations/frame lors d'un drag. Utiliser `draw_polyline(pts, ...)` + `draw_line(pts[pts.size()-1], pts[0], ...)` pour fermer sans copie.
- **`_draw()` — garde finale** : toujours vérifier `if pts.size() < 3: continue` avant tout appel de dessin, même si `drawable = true` (protection contre états transitoires).
- **PERF CRITIQUE — GPU mesh RID persistant** : ne JAMAIS utiliser `canvas_item_add_triangle_array` dans `_draw()` (copie ~864 Ko de vertex/index data à chaque appel). Architecture correcte : (1) dans `_apply_reproject_results()`, appeler `RenderingServer.mesh_clear(rid)` puis `mesh_add_surface_from_arrays(rid, PRIMITIVE_TRIANGLES, arrays)` — upload unique vers GPU ; (2) dans `_draw()`, appeler uniquement `RenderingServer.canvas_item_add_mesh(get_canvas_item(), rid, Transform2D.IDENTITY, color)` — référence µs, aucune copie. Initialiser le RID dans `_ready()` via `RenderingServer.mesh_create()`, libérer dans `_notification(NOTIFICATION_PREDELETE)`. Si tous les sommets ont la même couleur, passer la couleur en paramètre modulate de `canvas_item_add_mesh` et omettre `ARRAY_COLOR` (économise 384 Ko/reproject). **GARDE OBLIGATOIRE** : ne jamais appeler `canvas_item_add_mesh` avec un mesh vide (no surfaces) — déclenche `_texture_2d_update: p_image.is_null()` en C++. Utiliser un flag `_fill_has_surface: bool = false`, le mettre à true après le premier `mesh_add_surface_from_arrays`, et vérifier ce flag dans `_draw()` avant d'appeler `canvas_item_add_mesh`. **PRIMITIVE_LINES via canvas_item_add_mesh en 2D** : instable en Forward Plus — continuer à utiliser `draw_multiline` pour les bordures.
- **Artefact clip horizon — pick by area** : quand `Geometry2D.intersect_polygons` retourne plusieurs fragments (polygone partiellement derrière l'horizon), choisir le fragment de plus grande AIRE (Shoelace `0.5 * |Σ(xi*yj - xj*yi)|`), pas le plus grand par vertex count. Un petit fragment peut avoir beaucoup de sommets d'arc horizon et un grand count mais une aire négligeable — ce serait un artefact sélectionné à tort.
- **PERF CRITIQUE — précalcul trig par point dans `load_data()`** : `sin(lat)`, `cos(lat)`, et `lon * DEG2RAD` sont constants pour la vie du node (lonlat ne change jamais). Les calculer dans `load_data()` et stocker dans l'entry : `lat_sins: PackedFloat32Array`, `lat_coss: PackedFloat32Array`, `lon_rads: PackedFloat32Array`. De même pour le centroïde : `cent_sin_lat`, `cent_cos_lat`, `cent_lon_rad`. Dans le worker, appeler `project_polygon_precomp()` avec ces tableaux au lieu de `project_polygon_fast()`. Économie : ~2 trig + 2 multiplications par point par frame → ~4–5 ms sur 24 846 pts. Cache aussi `c_dlon = cos(dlon)` avant le if/else pour éviter le double appel `cos(dlon)` par point visible.
- **PERF — Worker thread reprojection** : lancer `_reproject()` sur `Thread.new().start(func(): _do_reproject_async(...))` pour libérer le main thread. Le worker lit `entry.lonlat`/`centroid`/`screen_points`/`tri_indices`/`drawable` + les tableaux précalculés (safe : écrits seulement par `_apply_reproject_results` via `call_deferred`, jamais en même temps). Le batch GPU est construit ENTIÈREMENT dans le worker. `_apply_reproject_results` (call_deferred → main thread) fait un swap O(1) des arrays. Pattern : `_worker_thread.is_alive()` → `_worker_pending = true` (re-run après).
- **PERF — `new_colors.fill(COLOR_LAND_DEFAULT)`** : dans le worker, réserver `new_colors.resize(total_verts)` puis `new_colors.fill(...)` (C++ bulk) — élimine la boucle GDScript par sommet.
- **Hover overlay** : NE PAS stocker la couleur hover dans le batch principal. Garder `_hovered_entries: Array` (liste de réf. directes) + dessiner `draw_colored_polygon(h_pts, HOVER_OVERLAY)` EN DERNIER dans `_draw()` pour CHAQUE entry. **PIÈGE multi-polygone** : un pays (France = métropole + Corse + DOM, USA, Russie...) a plusieurs `_polygon_entries`. `_hovered_entry` (singulier) stocke la DERNIERE entry → le mainland peut être invisible. Toujours utiliser `_hovered_entries: Array` et appeler `.append(entry)` dans `_handle_hover`. Zéro rebuild batch au hover — juste `queue_redraw()` via `_hover_dirty`.
- **Double-draw** : `_handle_hover()` et `_reproject()` appellent tous les deux `queue_redraw()` → 2 `_draw()` par frame. Fix : `_handle_hover()` pose `_hover_dirty = true` au lieu de `queue_redraw()`. `_process()` consomme `_hover_dirty` dans un `elif` après le bloc `_reproject_pending`, garantissant 1 redraw max par frame.
- **`tri_indices` et topologie** : les indices de triangulation ne changent que si la topologie change (passage full-visible ↔ partial-visible). En chemin rapide (sentinelle screen_points.size() == lonlat.size()), les tri_indices restent valides — juste mettre à jour screen_points.
- **`horizon_crossing` — trig center une seule fois** : pré-calculer `sin_lat0`, `cos_lat0`, `lon0` UNE FOIS au début de `horizon_crossing`, puis inliner le calcul dans la boucle de bisection au lieu d'appeler `cos_c()` 16 fois. Évite 832 appels GDScript par reproject (16 iterations × 52 crossings).
- **`project_polygon_fast()`** : variante de `project_polygon()` qui accepte `sin_lat0`/`cos_lat0`/`lon0_rad` pré-calculés. Appeler depuis `_reproject()` qui les calcule UNE FOIS pour tous les polygones du frame. `project_polygon()` reste un wrapper de compatibilité. Économise 547 × 4 trig ops/frame.
- **Centroide pré-cull** : stocker `"centroid": Vector2(lon_mean, lat_mean)` dans chaque entry au moment de `load_data()`. Dans `_reproject()`, calculer `cos_c` pour le centroide avant d'appeler `project_polygon_fast` ; si `cos_c < -0.2` (12° de marge), skip total. Élimine ~40% des appels. Éviter un seuil trop agressif (ex: -0.5) qui couperait les polygones en bord de globe.
- **PERF — Culling per-polygone (cull_cos)** : un seuil fixe `-0.2` est trop permissif pour les petites îles (elles continuent d'être projetées jusqu'à 11° derrière l'horizon) et trop agressif pour les grands pays. À la place, pré-calculer dans `load_data()` le rayon angulaire max du polygone `max_ang_rad = max(acos(centroid·vertex))` sur tous les sommets, puis `cull_cos = -sin(max_ang_rad + 0.05)`. Le polygone est **garanti** invisible quand `cos_c < cull_cos`. Résultat : petites îles cull_cos ≈ -0.06, grande Russie ≈ -0.44. ~2× moins de projections par frame pendant un drag.
- **Artefact fill «hors-eau»** (ex: Italie, côtes dalmates) : quand `project_polygon_precomp` insère des points d'arc horizon (pts.size() ≠ lonlat.size()), la triangulation directe du polygone non-clippé peut produire des triangles qui dépassent la côte visible. FIX : pour le chemin «arc inséré», TOUJOURS appeler `Geometry2D.intersect_polygons(pts, horizon_poly)` avant `triangulate_polygon`. Ne plus tenter `triangulate_polygon(pts)` sans clip dans ce cas.
- **Artefact bordures «dans l'eau»** : `Geometry2D.intersect_polygons` ajoute des segments le long du cercle horizon dans le polygone résultant (les deux extrémités sont à `length = radius`). Si on inclut ces segments dans `_border_lines`, des lignes artificielles apparaissent à l'horizon. FIX : dans la boucle de construction des bordures, ne pas émettre un segment si les deux points vérifient `|len² - r²| < radius*3` (≈ 1.5px de tolérance). Le segment de fermeture aussi.
- **project.godot — réglages perf** : `run/max_fps=0` (dé-cappé), `display/window/vsync/vsync_mode=0` (VSync off), `physics/common/physics_ticks_per_second=20` (inutile de faire tourner la physique à 60Hz pour un jeu sans corps physiques), `physics/common/max_physics_steps_per_frame=1`, `rendering/driver/threads/thread_model=2` (rendu multi-thread).
- **FPS counter** : créer `Label` programmatiquement dans `_ready()` et le rattacher à `$UI`; mettre à jour avec `Engine.get_frames_per_second()` dans `_process()`. **ATTENTION** : vérifier que l'initialisation (`_fps_label = Label.new()`) est bien dans `_ready()` — un `multi_replace` partiellement échoué peut avoir écrit l'accès dans `_process()` sans écrire l'initialisation, résultant en `Invalid assignment on Nil` au runtime.
- **load_data() doit appeler _reproject()** à la fin, sinon le globe reste vide au lancement.
- **Zoom par défaut globe** : `minf(vp_size.x, vp_size.y) * 0.65` dans `map_manager._ready()` (ex-0.52 trop loin). `ZOOM_MIN = 500`, `ZOOM_MAX = 3600` (×2 plus proche qu'avant).
- **Persistence des paramètres** : utiliser `ConfigFile` avec `user://settings.cfg`. Pattern : `load_settings()` dans `PauseMenu._ready()` APRÈS les fallbacks OS (détection résolution + fullscreen), pour que le fichier de config écrase les valeurs. `save_settings()` à la fin de chaque handler `_on_*`. Méthode `apply_all_settings()` qui re-émet chaque `settings_changed` — appelée depuis `MapManager._ready()` APRÈS connexion du signal (ordre : PauseMenu._ready() → MapManager._ready() → apply_all_settings()). Ainsi les settings chargés sont appliqués dès le lancement.
- **AutoLoad singleton (GameState)** : pour transmettre des données entre scènes (`change_scene_to_file`), utiliser un AutoLoad défini dans `project.godot` sous `[autoload]` : `GameState="*res://scripts/autoload/game_state.gd"`. Le `*` déclenche l'instanciation. Accès global via `GameState.current_country` depuis n'importe quelle scène.
- **Scène détail pays (double-clic)** : détection dans `globe_view._handle_click()` via `Time.get_ticks_msec()`. Si même pays + délai < 400ms → `country_double_clicked.emit(country)`. MapManager stocke `GameState.current_country = country_dict` puis `change_scene_to_file("res://scenes/ui/country_detail.tscn")`. CountryDetail projette les polygones avec projection équirectangulaire corrigée latitude : `x = (lon - lon0) * cos(lat0_rad)`, `y = -(lat - lat0)`, scaling par bounding box pour tenir dans 68% du viewport.
- **_fill_has_surface reset** : dans `_apply_reproject_results`, ajouter `else: _fill_has_surface = false` quand `verts.size() == 0` (après `mesh_clear` sans `mesh_add_surface_from_arrays`). Sans ça, `_fill_has_surface` reste `true` d'une frame précédente et `canvas_item_add_mesh` est appelé sur un mesh vide → `_texture_2d_update` error.

## Règles importantes
- Ne jamais hardcoder des données géographiques dans les scripts : les charger depuis `res://data/`
- Les polygones géographiques viennent de Natural Earth (domaine public)
- Les transitions caméra se font toujours avec `Tween` (jamais de téléportation)
- Chaque région (continent/pays) est une `Area2D` avec `CollisionPolygon2D` + `Polygon2D`
- Le niveau de détail (continents vs pays) se gère via des calques (`CanvasLayer` ou groupes de nœuds)
- Les shaders doivent être dans `res://shaders/` et documentés avec leur effet

## Style visuel confirmé
Référence : [DataViz Dojo SVG Map Generator](https://dojo.amcharts.com/svg-map-generator/) – style Globe (Orthographic)
- Fond ocean : `#2D4A4A` (teal foncé)
- Terres : `#D4C5A9` (beige/crème)
- Bordures pays : légèrement plus sombre que la terre, 0.8px
- Bordures continent : absentes (même couleur, separation naturelle)
- Halo/rim du globe : blanc cassé en bord de sphère (effet éclairage)
- Style flat/minimaliste, pas de texture

## Données géographiques
- Source : [Natural Earth](https://www.naturalearthdata.com/) – domaine public
- Données : `ne_110m_admin_0_countries.geojson` (GitHub nvkelso/natural-earth-vector)
- Conversion : script Python `tools/geojson_to_godot.py` → `data/world_map_data.json`
- Format JSON : `{ countries: [{name, continent, polygons: [[[lon,lat]...]], centroid}], continents: [...] }`
- Coordonnées brutes lon/lat stockées, projection appliquée au runtime en GDScript
- Pas de dépendances Python externes (stdlib uniquement : json, math, urllib)

## Projections cartographiques
- **Vue globe** : projection **orthographique** (donne l'illusion du globe vu de l'espace)
  - `x = R * cos(lat) * sin(lon - lon0)`
  - `y = -R * (cos(lat0)*sin(lat) - sin(lat0)*cos(lat)*cos(lon-lon0))`
  - Point invisible si `sin(lat0)*sin(lat) + cos(lat0)*cos(lat)*cos(lon-lon0) < 0`
  - Centre animable (lon0, lat0) → rotation du globe vers un continent
- **Vue continent** : projection **Lambert Azimuthal Equal-Area** centrée sur le continent

## Architecture de la vue globe
- Frame overlay (CanvasLayer, z=10) : `ColorRect` plein écran + shader `globe_rim.gdshader`
  - Transparent dans le cercle du globe → laisse voir les polygones
  - Couleur ocean en dehors → masque les polygones qui dépassent
  - Halo lumineux sur le bord → effet rim light
- Ocean circle (Polygon2D, cercle 128 segments) : dessous des polygones terres
- Country polygons (RegionPolygon extends Node2D) : `_draw()` custom, reprojetés quand le centre change
- Horizon clipping : bisection binaire (16 itérations) pour trouver le point d'intersection horizon

## Interactions carte
- Globe mode : clic pays → détecte continent → anime globe_center vers centroïde continent → fade → continent mode
- Continent mode : Camera2D zoom/pan, clic pays → détail pays
- Molette souris → zoom (globe_radius ou Camera2D.zoom selon mode)
- Clic-glisser → panoramique (Camera2D en mode continent)
- Hover → tooltip avec nom du continent/pays
- Bouton retour → revenir mode globe

## Transitions
- Toujours via `Tween` (durée ~0.8s, ease IN_OUT)
- Globe center animate en tween sur (lon0, lat0)
- Fade croisé entre GlobeView et ContinentView via modulate.a

## Améliorations à retenir (apprentissages)
- Godot 4.6, Jolt Physics activé par défaut dans ce projet
- Renderer Forward Plus (pas compatible avec certains shaders CanvasItem anciens)
- DataViz Dojo = bonne référence visuelle mais ne fournit pas de données interactives
- Pas de dépendances Python externes obligatoires, mais **shapely 2.x** est installé sur la machine du développeur et utilisé par `geojson_to_godot.py`
- **RDP → self-intersections** : l'algorithme Ramer-Douglas-Peucker avec `tolerance >= 0.1°` peut générer des polygones auto-intersectants (ex: côte du Golfe des USA), ce qui fait échouer `Geometry2D.triangulate_polygon` et rend le pays invisible. **Toujours utiliser `shapely.simplify(tol, preserve_topology=True)`** au lieu du RDP custom pour garantir des polygones valides. Fallback : RDP à `tolerance=0.08` si shapely absent.
- **`tolerance=0.05`** (shapely preserve_topology) + **`MIN_POLYGON_AREA=0.15`** : donne ~480KB JSON, ~25 000 points, frontières détaillées. `tolerance=0.15` réduit à 238KB mais les frontières sont trop simplifiées visuellement. Avec le worker thread, 25 000 points restent performants.
- **`Projection`** est un built-in Godot 4 (matrice 4×4) → utiliser `MapProjection` ou autre nom
- **`draw_colored_polygon(pts, color)`** prend un `Color` unique (pas `PackedColorArray`) — pour couleurs par sommet : `draw_polygon(pts, PackedColorArray)`
- Nœuds visuels définis dans `.tscn`, scripts n'utilisent que `@onready` pour les référencer (pas `New()`)
- `Camera2D.enabled = false` dans le `.tscn` quand plusieurs vues coexistent
- Ajouter `if not visible: return` au début de `_input()` sur les Node2D pour éviter les conflits entre vues
- **Drag vs clic** : utiliser un seuil pixel (`DRAG_CLICK_THRESHOLD = 6.0`) pour distinguer drag (rotation) de clic (action)
- **Zoom doux** : stocker `_target_radius` + interpolation exponentielle `lerpf(r, target, 1.0 - pow(0.01, delta))` — frame-rate independent, ~0.3s de décélération
- **Inertie drag** : accumuler `_drag_velocity` (deg/frame) dans `_input`, appliquer `*= DRAG_INERTIA` dans `_process` après relâchement
- **Transitions cartoon pro** : `TRANS_CUBIC EASE_IN_OUT` pour rotations globe ; `TRANS_SPRING` pour les transitions UI ponctuelles (bounce)
- **`interactive: bool`** flag sur GlobeView : `false` pendant les animations MapManager pour éviter conflits tween/drag

## Gitignore recommandé
Pour garder le dépôt propre des fichiers générés localement (imports Godot, caches, builds, fichiers IDE), ajoutez un fichier `.gitignore` à la racine du projet. Un exemple adapté au projet est créé en `.gitignore` et contient :

```gitignore
# OS files
.DS_Store
Thumbs.db
desktop.ini

# IDE / Editor
.vscode/
.idea/
*.code-workspace

# Godot
.import/
.export/
export_presets.cfg
import_presets.cfg
*.import
*.imported
.mono/
.godot/

# Python
__pycache__/
*.py[cod]

# Build / temp
build/
bin/
obj/
*.log
*~
``` 

Conseil : adaptez ce `.gitignore` selon vos besoins locaux (si vous utilisez C#/.mono, CI, ou stockez des assets temporaires).

