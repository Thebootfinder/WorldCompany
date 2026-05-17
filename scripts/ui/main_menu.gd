## Écran de démarrage — premier écran affiché au lancement du jeu.
## Construit entièrement en code (même pattern que PauseMenu).
## Boutons : Jouer → charge world_map.tscn | Paramètres → panneau settings | Quitter.
class_name MainMenu
extends Control

const SCENE_WORLD_MAP := "res://scenes/world_map.tscn"

const WINDOW_SIZES: Array = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]
const WINDOW_SIZE_LABELS: Array  = ["1280 × 720", "1600 × 900", "1920 × 1080", "2560 × 1440", "3840 × 2160"]
const ROTATION_LABELS: Array     = ["Lente", "Normale", "Rapide"]
const ROTATION_VALUES: Array     = [0.5, 1.0, 2.0]
const FPS_VALUES: Array          = [60, 120, 144, 240, 360, 0]
const FPS_LABELS: Array          = ["60", "120", "144", "240", "360", "Illimité"]
const SETTINGS_PATH              := "user://settings.cfg"

## État des paramètres système (appliqués directement via DisplayServer).
var fullscreen:           bool = false
var window_size_index:    int  = 2   ## défaut 1920×1080
var show_fps:             bool = true
var show_borders:         bool = true
var rotation_speed_index: int  = 1
var max_fps_index:        int  = 5   ## défaut : Illimité

## Refs panneaux (créés dans _ready).
var _main_panel:     PanelContainer
var _settings_panel: PanelContainer

## Refs boutons paramètres.
var _fullscreen_btn: Button
var _fps_btn:        Button
var _borders_btn:    Button
var _window_ob:      OptionButton
var _rotation_ob:    OptionButton
var _max_fps_ob:     OptionButton


func _ready() -> void:
	## Synchro depuis DisplayServer pour refléter l'état réel de la fenêtre.
	fullscreen = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	var cur: Vector2i = DisplayServer.window_get_size()
	for i in WINDOW_SIZES.size():
		if WINDOW_SIZES[i] == cur:
			window_size_index = i
			break
	load_settings()

	## Couvre l'écran entier (root scene — se redimensionne avec la fenêtre).
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	## Fond couleur océan (cohérent avec le style globe).
	var bg := ColorRect.new()
	bg.color = Color(0.178, 0.290, 0.290, 1.0)  ## #2D4A4A
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	## Conteneur centré pour les panneaux.
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_build_main_panel(center)
	_build_settings_panel(center)


# ── Panneau principal ──────────────────────────────────────────────────────────

func _build_main_panel(center: CenterContainer) -> void:
	_main_panel = PanelContainer.new()
	_main_panel.custom_minimum_size = Vector2(380, 0)

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color                   = Color(0.07, 0.12, 0.12, 0.97)
	panel_style.set_border_width_all(1)
	panel_style.border_color               = Color(0.831, 0.773, 0.663, 0.45)
	panel_style.corner_radius_top_left     = 10
	panel_style.corner_radius_top_right    = 10
	panel_style.corner_radius_bottom_left  = 10
	panel_style.corner_radius_bottom_right = 10
	_main_panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(_main_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   40)
	margin.add_theme_constant_override("margin_right",  40)
	margin.add_theme_constant_override("margin_top",    40)
	margin.add_theme_constant_override("margin_bottom", 40)
	_main_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	margin.add_child(vbox)

	## Titre
	var title := Label.new()
	title.text                 = "WORLD COMPANY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 34)
	title.add_theme_color_override("font_color", Color(0.831, 0.773, 0.663))
	vbox.add_child(title)

	## Sous-titre
	var subtitle := Label.new()
	subtitle.text                 = "Carte du monde interactive"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.60, 0.56, 0.48, 0.75))
	vbox.add_child(subtitle)

	vbox.add_child(_make_separator())

	## Bouton Jouer
	var play_btn := _make_btn()
	play_btn.text = "▷  Jouer"
	play_btn.pressed.connect(_on_play_pressed)
	vbox.add_child(play_btn)

	## Bouton Paramètres
	var settings_btn := _make_btn()
	settings_btn.text = "⚙  Paramètres"
	settings_btn.pressed.connect(_on_settings_pressed)
	vbox.add_child(settings_btn)

	vbox.add_child(_make_separator())

	## Bouton Quitter (style rougeâtre distinct)
	var quit_btn := _make_quit_btn()
	quit_btn.text = "✕  Quitter"
	quit_btn.pressed.connect(func(): get_tree().quit())
	vbox.add_child(quit_btn)


# ── Panneau paramètres ─────────────────────────────────────────────────────────

func _build_settings_panel(center: CenterContainer) -> void:
	_settings_panel = PanelContainer.new()
	_settings_panel.custom_minimum_size = Vector2(380, 0)
	_settings_panel.visible = false

	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color                   = Color(0.07, 0.12, 0.12, 0.97)
	panel_style.set_border_width_all(1)
	panel_style.border_color               = Color(0.831, 0.773, 0.663, 0.45)
	panel_style.corner_radius_top_left     = 10
	panel_style.corner_radius_top_right    = 10
	panel_style.corner_radius_bottom_left  = 10
	panel_style.corner_radius_bottom_right = 10
	_settings_panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(_settings_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left",   36)
	margin.add_theme_constant_override("margin_right",  36)
	margin.add_theme_constant_override("margin_top",    32)
	margin.add_theme_constant_override("margin_bottom", 32)
	_settings_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	margin.add_child(vbox)

	var title := Label.new()
	title.text                 = "PARAMÈTRES"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", Color(0.831, 0.773, 0.663))
	vbox.add_child(title)
	vbox.add_child(_make_separator())

	_fps_btn        = _make_btn(); vbox.add_child(_fps_btn)
	_borders_btn    = _make_btn(); vbox.add_child(_borders_btn)
	_fullscreen_btn = _make_btn(); vbox.add_child(_fullscreen_btn)
	_window_ob   = _make_option_row(vbox, "□  Fenêtre :", WINDOW_SIZE_LABELS, window_size_index)
	_rotation_ob = _make_option_row(vbox, "↻  Rotation :", ROTATION_LABELS, rotation_speed_index)
	_max_fps_ob  = _make_option_row(vbox, "◉  FPS max :", FPS_LABELS, max_fps_index)

	vbox.add_child(_make_separator())

	var back_btn := _make_btn()
	back_btn.text = "← Retour"
	back_btn.pressed.connect(_on_settings_back_pressed)
	vbox.add_child(back_btn)

	_fps_btn.pressed.connect(_on_fps_toggled)
	_borders_btn.pressed.connect(_on_borders_toggled)
	_fullscreen_btn.pressed.connect(_on_fullscreen_toggled)
	_window_ob.item_selected.connect(_on_window_size_selected)
	_rotation_ob.item_selected.connect(_on_rotation_selected)
	_max_fps_ob.item_selected.connect(_on_max_fps_selected)

	_refresh_labels()


# ── Handlers ──────────────────────────────────────────────────────────────────

func _on_play_pressed() -> void:
	get_tree().change_scene_to_file(SCENE_WORLD_MAP)


func _on_settings_pressed() -> void:
	_main_panel.visible     = false
	_settings_panel.visible = true


func _on_settings_back_pressed() -> void:
	_settings_panel.visible = false
	_main_panel.visible     = true


func _on_fps_toggled() -> void:
	show_fps = not show_fps
	save_settings()
	_refresh_labels()


func _on_borders_toggled() -> void:
	show_borders = not show_borders
	save_settings()
	_refresh_labels()


func _on_fullscreen_toggled() -> void:
	fullscreen = not fullscreen
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen \
			else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(mode)
	if not fullscreen:
		var target_size: Vector2i = WINDOW_SIZES[window_size_index]
		DisplayServer.window_set_size(target_size)
		DisplayServer.window_set_position(
			(DisplayServer.screen_get_size() - target_size) / 2
		)
	save_settings()
	_refresh_labels()


func _on_window_size_selected(idx: int) -> void:
	window_size_index = idx
	if not fullscreen:
		var target_size: Vector2i = WINDOW_SIZES[window_size_index]
		DisplayServer.window_set_size(target_size)
		DisplayServer.window_set_position(
			(DisplayServer.screen_get_size() - target_size) / 2
		)
	save_settings()


func _on_rotation_selected(idx: int) -> void:
	rotation_speed_index = idx
	save_settings()


func _on_max_fps_selected(idx: int) -> void:
	max_fps_index = idx
	Engine.max_fps = FPS_VALUES[max_fps_index]
	save_settings()


func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	show_fps             = cfg.get_value("settings", "show_fps",             show_fps)
	show_borders         = cfg.get_value("settings", "show_borders",         show_borders)
	fullscreen           = cfg.get_value("settings", "fullscreen",           fullscreen)
	window_size_index    = cfg.get_value("settings", "window_size_index",    window_size_index)
	rotation_speed_index = cfg.get_value("settings", "rotation_speed_index", rotation_speed_index)
	max_fps_index        = cfg.get_value("settings", "max_fps_index",        max_fps_index)
	## Appliquer immédiatement les valeurs chargées.
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen \
			else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(mode)
	if not fullscreen:
		var target_size: Vector2i = WINDOW_SIZES[window_size_index]
		DisplayServer.window_set_size(target_size)
		DisplayServer.window_set_position(
			(DisplayServer.screen_get_size() - target_size) / 2
		)
	Engine.max_fps = FPS_VALUES[max_fps_index]


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "show_fps",             show_fps)
	cfg.set_value("settings", "show_borders",         show_borders)
	cfg.set_value("settings", "fullscreen",           fullscreen)
	cfg.set_value("settings", "window_size_index",    window_size_index)
	cfg.set_value("settings", "rotation_speed_index", rotation_speed_index)
	cfg.set_value("settings", "max_fps_index",        max_fps_index)
	cfg.save(SETTINGS_PATH)


func _refresh_labels() -> void:
	_fps_btn.text        = ("✓" if show_fps else "○") + "  Compteur FPS"
	_borders_btn.text    = ("✓" if show_borders else "○") + "  Frontières"
	_fullscreen_btn.text = ("✓" if fullscreen else "○") + "  Mode plein écran"
	_window_ob.selected  = window_size_index
	_window_ob.disabled  = fullscreen
	_rotation_ob.selected = rotation_speed_index
	_max_fps_ob.selected  = max_fps_index


# ── Helpers UI ────────────────────────────────────────────────────────────────

## Bouton standard (teal foncé, bordure beige).
func _make_btn() -> Button:
	var btn := Button.new()

	var normal := StyleBoxFlat.new()
	normal.bg_color                    = Color(0.10, 0.18, 0.18, 0.92)
	normal.set_border_width_all(1)
	normal.border_color                = Color(0.831, 0.773, 0.663, 0.60)
	normal.corner_radius_top_left      = 5
	normal.corner_radius_top_right     = 5
	normal.corner_radius_bottom_left   = 5
	normal.corner_radius_bottom_right  = 5
	normal.content_margin_left         = 16.0
	normal.content_margin_right        = 16.0
	normal.content_margin_top          = 10.0
	normal.content_margin_bottom       = 10.0

	var hover := StyleBoxFlat.new()
	hover.bg_color                     = Color(0.16, 0.28, 0.28, 0.98)
	hover.set_border_width_all(1)
	hover.border_color                 = Color(0.831, 0.773, 0.663, 1.0)
	hover.corner_radius_top_left       = 5
	hover.corner_radius_top_right      = 5
	hover.corner_radius_bottom_left    = 5
	hover.corner_radius_bottom_right   = 5
	hover.content_margin_left          = 16.0
	hover.content_margin_right         = 16.0
	hover.content_margin_top           = 10.0
	hover.content_margin_bottom        = 10.0

	var disabled_style := StyleBoxFlat.new()
	disabled_style.bg_color                    = Color(0.07, 0.10, 0.10, 0.55)
	disabled_style.set_border_width_all(1)
	disabled_style.border_color                = Color(0.45, 0.42, 0.38, 0.25)
	disabled_style.corner_radius_top_left      = 5
	disabled_style.corner_radius_top_right     = 5
	disabled_style.corner_radius_bottom_left   = 5
	disabled_style.corner_radius_bottom_right  = 5
	disabled_style.content_margin_left         = 16.0
	disabled_style.content_margin_right        = 16.0
	disabled_style.content_margin_top          = 10.0
	disabled_style.content_margin_bottom       = 10.0

	btn.add_theme_stylebox_override("normal",   normal)
	btn.add_theme_stylebox_override("hover",    hover)
	btn.add_theme_stylebox_override("pressed",  hover)
	btn.add_theme_stylebox_override("focus",    normal)
	btn.add_theme_stylebox_override("disabled", disabled_style)
	btn.add_theme_color_override("font_color",          Color(0.831, 0.773, 0.663))
	btn.add_theme_color_override("font_hover_color",    Color(1.0, 0.95, 0.80))
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.42, 0.38, 0.55))
	btn.add_theme_font_size_override("font_size", 17)
	return btn


## Bouton Quitter (rouge discret — attire moins l'œil que les autres).
func _make_quit_btn() -> Button:
	var btn := Button.new()

	var normal := StyleBoxFlat.new()
	normal.bg_color                    = Color(0.12, 0.08, 0.08, 0.92)
	normal.set_border_width_all(1)
	normal.border_color                = Color(0.75, 0.40, 0.40, 0.60)
	normal.corner_radius_top_left      = 5
	normal.corner_radius_top_right     = 5
	normal.corner_radius_bottom_left   = 5
	normal.corner_radius_bottom_right  = 5
	normal.content_margin_left         = 16.0
	normal.content_margin_right        = 16.0
	normal.content_margin_top          = 10.0
	normal.content_margin_bottom       = 10.0

	var hover := StyleBoxFlat.new()
	hover.bg_color                     = Color(0.22, 0.10, 0.10, 0.98)
	hover.set_border_width_all(1)
	hover.border_color                 = Color(0.90, 0.40, 0.40, 1.0)
	hover.corner_radius_top_left       = 5
	hover.corner_radius_top_right      = 5
	hover.corner_radius_bottom_left    = 5
	hover.corner_radius_bottom_right   = 5
	hover.content_margin_left          = 16.0
	hover.content_margin_right         = 16.0
	hover.content_margin_top           = 10.0
	hover.content_margin_bottom        = 10.0

	btn.add_theme_stylebox_override("normal",  normal)
	btn.add_theme_stylebox_override("hover",   hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus",   normal)
	btn.add_theme_color_override("font_color",       Color(0.85, 0.55, 0.55))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.70, 0.70))
	btn.add_theme_font_size_override("font_size", 17)
	return btn


func _make_separator() -> HSeparator:
	var sep := HSeparator.new()
	sep.add_theme_color_override("separator_color", Color(0.831, 0.773, 0.663, 0.25))
	return sep


## OptionButton stylé cohérent avec les boutons (fond sombre, texte beige).
func _make_option_btn() -> OptionButton:
	var ob := OptionButton.new()

	var normal := StyleBoxFlat.new()
	normal.bg_color                    = Color(0.10, 0.18, 0.18, 0.92)
	normal.set_border_width_all(1)
	normal.border_color                = Color(0.831, 0.773, 0.663, 0.60)
	normal.corner_radius_top_left      = 5
	normal.corner_radius_top_right     = 5
	normal.corner_radius_bottom_left   = 5
	normal.corner_radius_bottom_right  = 5
	normal.content_margin_left         = 12.0
	normal.content_margin_right        = 12.0
	normal.content_margin_top          = 9.0
	normal.content_margin_bottom       = 9.0

	var hover := StyleBoxFlat.new()
	hover.bg_color                     = Color(0.16, 0.28, 0.28, 0.98)
	hover.set_border_width_all(1)
	hover.border_color                 = Color(0.831, 0.773, 0.663, 1.0)
	hover.corner_radius_top_left       = 5
	hover.corner_radius_top_right      = 5
	hover.corner_radius_bottom_left    = 5
	hover.corner_radius_bottom_right   = 5
	hover.content_margin_left          = 12.0
	hover.content_margin_right         = 12.0
	hover.content_margin_top           = 9.0
	hover.content_margin_bottom        = 9.0

	ob.add_theme_stylebox_override("normal",  normal)
	ob.add_theme_stylebox_override("hover",   hover)
	ob.add_theme_stylebox_override("pressed", hover)
	ob.add_theme_stylebox_override("focus",   normal)
	ob.add_theme_color_override("font_color",       Color(0.831, 0.773, 0.663))
	ob.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.80))
	ob.add_theme_color_override("arrow_color",      Color(0.831, 0.773, 0.663, 0.80))
	ob.add_theme_font_size_override("font_size", 17)

	## Style du popup déroulant
	var popup := ob.get_popup()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color                   = Color(0.07, 0.12, 0.12, 0.97)
	panel_style.set_border_width_all(1)
	panel_style.border_color               = Color(0.831, 0.773, 0.663, 0.45)
	panel_style.corner_radius_top_left     = 5
	panel_style.corner_radius_top_right    = 5
	panel_style.corner_radius_bottom_left  = 5
	panel_style.corner_radius_bottom_right = 5
	var item_hover := StyleBoxFlat.new()
	item_hover.bg_color = Color(0.16, 0.28, 0.28, 0.98)
	item_hover.set_border_width_all(0)
	popup.add_theme_stylebox_override("panel", panel_style)
	popup.add_theme_stylebox_override("hover", item_hover)
	popup.add_theme_color_override("font_color",       Color(0.831, 0.773, 0.663))
	popup.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.80))
	popup.add_theme_font_size_override("font_size", 17)

	return ob


## Crée une rangée [Label + OptionButton], l'ajoute au parent, retourne l'OptionButton.
func _make_option_row(parent: VBoxContainer, label_text: String, items: Array, selected: int) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_color_override("font_color", Color(0.831, 0.773, 0.663))
	lbl.add_theme_font_size_override("font_size", 17)
	lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	lbl.custom_minimum_size.x = 130.0
	row.add_child(lbl)

	var ob := _make_option_btn()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in items:
		ob.add_item(item)
	ob.selected = selected
	row.add_child(ob)

	parent.add_child(row)
	return ob
