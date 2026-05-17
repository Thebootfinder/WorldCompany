## Contrôleur principal de la carte.
## Machine d'état : GLOBE → (animation) → CONTINENT → GLOBE
## Charge les données JSON et orchestre GlobeView / ContinentView / Tooltip.
class_name MapManager
extends Node2D

enum State { LOADING, GLOBE, ANIMATING, CONTINENT }

const DATA_PATH := "res://data/world_map_data.json"
const GLOBE_ANIM_DURATION  := 0.8   # secondes, rotation vers continent
const FADE_DURATION         := 0.4  # secondes, fondu globe ↔ continent
const ZOOM_MIN              := 500.0   # rayon minimum du globe (px) — un peu moins loin qu'avant
const ZOOM_MAX              := 3600.0  # rayon maximum du globe (px) — ×2 plus proche qu'avant
const ZOOM_SCROLL_FACTOR    := 1.06  # multiplicateur par cran de molette (ex-1.12 trop fort)
const ZOOM_CONTINENT_FACTOR := 2.5   # facteur de zoom lors du focus continent

var _state: State = State.LOADING
var _map_data: Dictionary = {}       # { countries, continents }
var _continents_index: Dictionary = {}  # continent_name → continent dict
var _countries_index: Dictionary  = {}  # country_name   → country dict
var _globe_radius:  float = 0.0         # rayon courant (px)
var _target_radius: float = 0.0         # rayon cible pour le zoom doux
var _original_radius: float = 0.0       # rayon de base avant zoom continent

# Nœuds définis dans world_map.tscn
@onready var _globe_view: GlobeView         = $GlobeView
@onready var _continent_view: ContinentView = $ContinentView
@onready var _globe_frame: ColorRect        = $FrameLayer/GlobeFrame
@onready var _tooltip: Tooltip              = $UI/Tooltip
@onready var _back_button: Button           = $UI/BackButton

var _fps_label: Label  ## Compteur FPS affiché en overlay

## Panneau d'info pays (créé programmatiquement dans _ready)
var _country_panel: PanelContainer
var _panel_name_label: Label
var _panel_continent_label: Label
var _panel_capital_label: Label
var _panel_pop_label: Label

# Nœuds instanciés depuis des scènes
@onready var _pause_menu: PauseMenu = $PauseMenu
@onready var _info_bar: InfoBar = $InfoBar


func _ready() -> void:
	var vp_size := get_viewport().get_visible_rect().size

	# Centrer les vues sur l'écran (dépendant de la résolution)
	_globe_view.position     = vp_size / 2.0
	_continent_view.position = vp_size / 2.0

	# Mettre à jour le shader du frame avec les dimensions réelles
	var globe_radius := minf(vp_size.x, vp_size.y) * 0.65  ## Plus proche par défaut (ex-0.52)
	var mat := _globe_frame.material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("viewport_size", vp_size)
		mat.set_shader_parameter("globe_radius_px", globe_radius)

	# Configurer le rayon du globe
	_globe_view.set_globe_radius(globe_radius)
	_globe_radius  = globe_radius
	_target_radius = globe_radius
	_original_radius = globe_radius
	# Masquer le bouton retour (inutilisé dans la vue simplifiée)
	_back_button.visible = false
	# Connecter les signaux
	_globe_view.region_hovered.connect(_on_globe_region_hovered)
	_globe_view.region_unhovered.connect(_on_globe_region_unhovered)
	_globe_view.continent_clicked.connect(_on_continent_clicked)
	_globe_view.country_double_clicked.connect(_on_country_double_clicked)
	_continent_view.country_hovered.connect(_on_country_hovered)
	_continent_view.country_unhovered.connect(_on_country_unhovered)
	_back_button.pressed.connect(_on_back_pressed)
	_pause_menu.resumed.connect(func(): _globe_view.interactive = true)
	_pause_menu.settings_changed.connect(_on_settings_changed)
	_pause_menu.main_menu_requested.connect(_on_main_menu_requested)

	# Compteur FPS (overlay haut-gauche)
	_fps_label = Label.new()
	_fps_label.name = "FPSLabel"
	_fps_label.position = Vector2(10.0, 58.0)  ## sous la barre d'info (hauteur 52px)
	_fps_label.add_theme_color_override("font_color", Color.WHITE)
	_fps_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.8))
	_fps_label.add_theme_constant_override("shadow_offset_x", 1)
	_fps_label.add_theme_constant_override("shadow_offset_y", 1)
	$UI.add_child(_fps_label)

	# Panneau info pays (ancré à droite, caché par défaut)
	_build_country_panel(vp_size)

	_load_data()

	## Appliquer les préférences chargées depuis le fichier de config.
	## À appeler après connexion des signaux pour que _on_settings_changed reçoive les émissions.
	_pause_menu.apply_all_settings()


# ── Chargement des données ─────────────────────────────────────────────────────

func _load_data() -> void:
	if not FileAccess.file_exists(DATA_PATH):
		_show_error("Fichier de données manquant : %s\nLancez : python tools/geojson_to_godot.py" % DATA_PATH)
		return

	var file := FileAccess.open(DATA_PATH, FileAccess.READ)
	var json := JSON.new()
	var err := json.parse(file.get_as_text())
	file.close()

	if err != OK:
		_show_error("Erreur de parsing JSON : %s" % json.get_error_message())
		return

	_map_data = json.data
	for cont in _map_data.continents:
		_continents_index[cont.name] = cont
	for country in _map_data.countries:
		_countries_index[country.name] = country

	_globe_view.load_data(_map_data.countries, _map_data.continents)
	var total_pop: int = 0
	for country in _map_data.countries:
		total_pop += int(country.get("population", 0))
	_info_bar.set_stats(
		_map_data.countries.size(),
		total_pop,
		_map_data.continents.size()
	)
	_state = State.GLOBE

# ── Zoom molette + zoom doux ─────────────────────────────────────────────

func _process(delta: float) -> void:
	if _fps_label.visible:
		_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()
	# Interpolation exponentielle vers le rayon cible (frame-rate indépendant)
	if absf(_globe_radius - _target_radius) > 0.5:
		_apply_globe_radius(lerpf(_globe_radius, _target_radius, 1.0 - pow(0.01, delta)))


func _input(event: InputEvent) -> void:
	## Echap → toggle menu pause (priorité absolue, avant tout autre input)
	if event.is_action_pressed("ui_cancel"):
		if _pause_menu.visible:
			_pause_menu.hide_menu()
			_globe_view.interactive = true
		else:
			_pause_menu.show_menu()
			_globe_view.interactive = false
		get_viewport().set_input_as_handled()
		return
	if _state == State.LOADING or _state == State.ANIMATING:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_radius = clampf(_target_radius * ZOOM_SCROLL_FACTOR, ZOOM_MIN, ZOOM_MAX)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_radius = clampf(_target_radius / ZOOM_SCROLL_FACTOR, ZOOM_MIN, ZOOM_MAX)
			get_viewport().set_input_as_handled()


func _apply_globe_radius(r: float) -> void:
	_globe_radius = r
	_globe_view.set_globe_radius(r)
	var mat := _globe_frame.material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("globe_radius_px", r)


## Applique un paramètre changé depuis le menu Paramètres.
func _on_settings_changed(key: String, value: Variant) -> void:
	match key:
		"show_fps":
			_fps_label.visible = value
		"show_borders":
			_globe_view.show_borders = value
			_globe_view.queue_redraw()
		"fullscreen":
			var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if value \
					else DisplayServer.WINDOW_MODE_WINDOWED
			DisplayServer.window_set_mode(mode)
		"window_size":
			## Appliquer la taille uniquement hors plein écran
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN:
				DisplayServer.window_set_size(value)
				DisplayServer.window_set_position(
					(DisplayServer.screen_get_size() - Vector2i(value)) / 2
				)
		"rotation_speed":
			_globe_view.drag_speed_multiplier = value
		"max_fps":
			Engine.max_fps = value

# ── Transitions ───────────────────────────────────────────────────────────────

func _on_continent_clicked(country_name: String) -> void:
	var country: Dictionary = _countries_index.get(country_name, {})
	if country.is_empty():
		return
	_show_country_info(country)


func _build_country_panel(vp_size: Vector2) -> void:
	_country_panel = PanelContainer.new()
	_country_panel.name = "CountryPanel"
	_country_panel.custom_minimum_size = Vector2(270.0, 0.0)
	_country_panel.position = Vector2(vp_size.x - 285.0, vp_size.y / 2.0 - 110.0)
	_country_panel.visible = false
	$UI.add_child(_country_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   14)
	margin.add_theme_constant_override("margin_right",  14)
	margin.add_theme_constant_override("margin_top",    10)
	margin.add_theme_constant_override("margin_bottom", 12)
	_country_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)

	# Ligne titre : nom + bouton fermer
	var title_row := HBoxContainer.new()
	vbox.add_child(title_row)

	_panel_name_label = Label.new()
	_panel_name_label.add_theme_font_size_override("font_size", 18)
	_panel_name_label.add_theme_color_override("font_color", Color.WHITE)
	_panel_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_name_label.clip_text = true
	title_row.add_child(_panel_name_label)

	var close_btn := Button.new()
	close_btn.text = "X"
	close_btn.flat = true
	close_btn.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	close_btn.pressed.connect(_on_country_panel_close)
	title_row.add_child(close_btn)

	# Continent / sous-région
	_panel_continent_label = Label.new()
	_panel_continent_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65))
	_panel_continent_label.add_theme_font_size_override("font_size", 12)
	vbox.add_child(_panel_continent_label)

	vbox.add_child(HSeparator.new())

	# Capitale
	_panel_capital_label = Label.new()
	_panel_capital_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	vbox.add_child(_panel_capital_label)

	# Population
	_panel_pop_label = Label.new()
	_panel_pop_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	vbox.add_child(_panel_pop_label)


func _show_country_info(country: Dictionary) -> void:
	_panel_name_label.text = country.get("name", "")

	var continent: String  = country.get("continent", "")
	var subregion: String  = country.get("subregion", "")
	if subregion.is_empty() or subregion == continent:
		_panel_continent_label.text = continent
	else:
		_panel_continent_label.text = "%s  —  %s" % [continent, subregion]

	var capital: String = country.get("capital", "")
	_panel_capital_label.text = "Capitale : %s" % (capital if not capital.is_empty() else "—")

	var pop: int = country.get("population", 0)
	_panel_pop_label.text = "Population : %s" % _format_population(pop)

	_country_panel.visible = true


func _on_country_panel_close() -> void:
	_country_panel.visible = false


static func _format_population(pop: int) -> String:
	if pop >= 1_000_000_000:
		return "%.1f Md" % (pop / 1_000_000_000.0)
	elif pop >= 1_000_000:
		return "%.1f M" % (pop / 1_000_000.0)
	elif pop >= 1_000:
		return "%d k" % int(pop / 1000.0)
	else:
		return str(pop)


func _crossfade_to_continent(cont: Dictionary) -> void:
	_continent_view.show_continent(cont, _map_data.countries)
	_continent_view.visible = true
	_continent_view.modulate.a = 0.0
	_continent_view.enable_camera()

	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(_globe_view, "modulate:a", 0.0, FADE_DURATION)
	tween.tween_property(_continent_view, "modulate:a", 1.0, FADE_DURATION)
	await tween.finished
	_globe_view.visible = false


func _on_back_pressed() -> void:
	pass  ## Non utilisé dans la vue simplifiée


func _on_main_menu_requested() -> void:
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


## Double-clic sur un pays → scène de détail pays.
func _on_country_double_clicked(country_name: String) -> void:
	var country: Dictionary = _countries_index.get(country_name, {})
	if country.is_empty():
		return
	GameState.current_country = country
	get_tree().change_scene_to_file("res://scenes/ui/country_detail.tscn")


# ── Signaux UI ────────────────────────────────────────────────────────────────

func _on_globe_region_hovered(continent_name: String) -> void:
	_tooltip.show_tooltip(continent_name)


func _on_globe_region_unhovered() -> void:
	_tooltip.hide_tooltip()


func _on_country_hovered(country_name: String) -> void:
	_tooltip.show_tooltip(country_name)


func _on_country_unhovered() -> void:
	_tooltip.hide_tooltip()


# ── Erreur ────────────────────────────────────────────────────────────────────

func _show_error(msg: String) -> void:
	push_error(msg)
	var lbl := Label.new()
	lbl.text = msg
	lbl.add_theme_color_override("font_color", Color.RED)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	add_child(lbl)
