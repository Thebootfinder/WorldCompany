## Menu pause — affiché sur Échap, masqué sur "Reprendre".
## Émet `resumed` pour que MapManager puisse réactiver l'interactivité du globe.
## Émet `settings_changed(key, value)` pour chaque paramètre modifié.
class_name PauseMenu
extends CanvasLayer

signal resumed
signal settings_changed(key: String, value: Variant)
signal main_menu_requested

## ── État des paramètres ──────────────────────────────────────────────────────
var show_fps:             bool = true
var show_borders:         bool = true
var fullscreen:           bool = false
## Cycle : 0 = Lente (0.5×) | 1 = Normale (1.0×) | 2 = Rapide (2.0×)
var rotation_speed_index: int  = 1
## Taille de fenêtre en mode fenêdré (index dans WINDOW_SIZES).
var window_size_index:    int  = 2  ## défaut 1920×1080## FPS max : 0 = illimité.
var max_fps_index:        int  = 5  ## défaut : illimité
const ROTATION_LABELS: Array = ["Lente", "Normale", "Rapide"]
const ROTATION_VALUES: Array = [0.5, 1.0, 2.0]
const WINDOW_SIZES:    Array = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]
const WINDOW_SIZE_LABELS: Array = ["1280 × 720", "1600 × 900", "1920 × 1080", "2560 × 1440", "3840 × 2160"]
const FPS_VALUES:  Array = [60, 120, 144, 240, 360, 0]
const FPS_LABELS:  Array = ["60", "120", "144", "240", "360", "Illimité"]
const SETTINGS_PATH := "user://settings.cfg"

## ── Refs nœuds scène ─────────────────────────────────────────────────────────
@onready var _main_panel: PanelContainer = $Root/Center/Panel

## ── Refs panneau paramètres (créé dans _ready) ───────────────────────────────
var _settings_panel: PanelContainer
var _fps_btn:          Button
var _borders_btn:      Button
var _fullscreen_btn:   Button
var _rotation_ob:      OptionButton
var _window_ob:        OptionButton  ## taille fenêtre (désactivé en plein écran)
var _max_fps_ob:       OptionButton  ## FPS max


func _ready() -> void:
	## Détecter la résolution courante pour initialiser l'index (fallback si pas de config)
	var cur: Vector2i = DisplayServer.window_get_size()
	for i in WINDOW_SIZES.size():
		if WINDOW_SIZES[i] == cur:
			window_size_index = i
			break
	## Synchro état plein écran (fallback si pas de config)
	fullscreen = DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	## Charger les préférences sauvegardées (écrase les fallbacks)
	load_settings()
	visible = false
	_build_settings_panel()


## ── Visibilité ───────────────────────────────────────────────────────────────

func show_menu() -> void:
	visible = true


func hide_menu() -> void:
	_settings_panel.visible = false
	_main_panel.visible     = true
	visible = false
	resumed.emit()


## ── Persistence des paramètres ───────────────────────────────────────────────────

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return  ## premier lancement : garder les défauts
	show_fps             = cfg.get_value("settings", "show_fps",             show_fps)
	show_borders         = cfg.get_value("settings", "show_borders",         show_borders)
	fullscreen           = cfg.get_value("settings", "fullscreen",           fullscreen)
	rotation_speed_index = cfg.get_value("settings", "rotation_speed_index", rotation_speed_index)
	window_size_index    = cfg.get_value("settings", "window_size_index",    window_size_index)
	max_fps_index        = cfg.get_value("settings", "max_fps_index",        max_fps_index)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "show_fps",             show_fps)
	cfg.set_value("settings", "show_borders",         show_borders)
	cfg.set_value("settings", "fullscreen",           fullscreen)
	cfg.set_value("settings", "rotation_speed_index", rotation_speed_index)
	cfg.set_value("settings", "window_size_index",    window_size_index)
	cfg.set_value("settings", "max_fps_index",        max_fps_index)
	cfg.save(SETTINGS_PATH)


## Émet tous les settings_changed pour que MapManager applique les paramètres chargés.
## Appeler depuis MapManager._ready() après connexion du signal.
func apply_all_settings() -> void:
	settings_changed.emit("show_fps",       show_fps)
	settings_changed.emit("show_borders",   show_borders)
	settings_changed.emit("rotation_speed", ROTATION_VALUES[rotation_speed_index])
	settings_changed.emit("max_fps",        FPS_VALUES[max_fps_index])
	settings_changed.emit("fullscreen",     fullscreen)
	if not fullscreen:
		settings_changed.emit("window_size", WINDOW_SIZES[window_size_index])


## ── Handlers connexions scène ─────────────────────────────────────────────────

func _on_resume_pressed() -> void:
	hide_menu()


func _on_settings_pressed() -> void:
	_main_panel.visible     = false
	_settings_panel.visible = true


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_main_menu_pressed() -> void:
	hide_menu()
	main_menu_requested.emit()


## ── Panneau paramètres (construit en code) ───────────────────────────────────

func _build_settings_panel() -> void:
	var center: CenterContainer = $Root/Center

	_settings_panel = PanelContainer.new()
	_settings_panel.custom_minimum_size = Vector2(360, 0)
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

	_fps_btn        = _make_toggle_btn(); vbox.add_child(_fps_btn)
	_borders_btn    = _make_toggle_btn(); vbox.add_child(_borders_btn)
	_fullscreen_btn = _make_toggle_btn(); vbox.add_child(_fullscreen_btn)
	_rotation_ob = _make_option_row(vbox, "↻  Rotation :", ROTATION_LABELS, rotation_speed_index)
	_window_ob   = _make_option_row(vbox, "□  Fenêtre :", WINDOW_SIZE_LABELS, window_size_index)
	_max_fps_ob  = _make_option_row(vbox, "⚡  FPS max :", FPS_LABELS, max_fps_index)

	vbox.add_child(_make_separator())

	var back_btn := _make_toggle_btn()
	back_btn.text = "← Retour"
	back_btn.pressed.connect(_on_settings_back_pressed)
	vbox.add_child(back_btn)

	_fps_btn.pressed.connect(_on_fps_toggled)
	_borders_btn.pressed.connect(_on_borders_toggled)
	_fullscreen_btn.pressed.connect(_on_fullscreen_toggled)
	_rotation_ob.item_selected.connect(_on_rotation_selected)
	_window_ob.item_selected.connect(_on_window_size_selected)
	_max_fps_ob.item_selected.connect(_on_max_fps_selected)

	_refresh_labels()


func _on_settings_back_pressed() -> void:
	_settings_panel.visible = false
	_main_panel.visible     = true


## ── Handlers paramètres ───────────────────────────────────────────────────────

func _on_fps_toggled() -> void:
	show_fps = not show_fps
	_refresh_labels()
	settings_changed.emit("show_fps", show_fps)
	save_settings()


func _on_borders_toggled() -> void:
	show_borders = not show_borders
	_refresh_labels()
	settings_changed.emit("show_borders", show_borders)
	save_settings()


func _on_fullscreen_toggled() -> void:
	fullscreen = not fullscreen
	_refresh_labels()
	settings_changed.emit("fullscreen", fullscreen)
	## En quittant le plein écran, restaurer la taille fenêtrée sélectionnée
	if not fullscreen:
		settings_changed.emit("window_size", WINDOW_SIZES[window_size_index])
	save_settings()


func _on_rotation_selected(idx: int) -> void:
	rotation_speed_index = idx
	settings_changed.emit("rotation_speed", ROTATION_VALUES[rotation_speed_index])
	save_settings()


func _on_window_size_selected(idx: int) -> void:
	window_size_index = idx
	settings_changed.emit("window_size", WINDOW_SIZES[window_size_index])
	save_settings()


func _on_max_fps_selected(idx: int) -> void:
	max_fps_index = idx
	settings_changed.emit("max_fps", FPS_VALUES[max_fps_index])
	save_settings()


## ── Helpers UI ───────────────────────────────────────────────────────────────

func _refresh_labels() -> void:
	_fps_btn.text        = ("✓" if show_fps     else "○") + "  Afficher les FPS"
	_borders_btn.text    = ("✓" if show_borders  else "○") + "  Afficher les bordures"
	_fullscreen_btn.text = ("✓" if fullscreen    else "○") + "  Mode plein écran"
	_rotation_ob.selected = rotation_speed_index
	_window_ob.selected   = window_size_index
	_window_ob.disabled   = fullscreen  ## inutile en plein écran
	_max_fps_ob.selected  = max_fps_index

func _make_toggle_btn() -> Button:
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

	btn.add_theme_stylebox_override("normal",  normal)
	btn.add_theme_stylebox_override("hover",   hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus",   normal)
	btn.add_theme_color_override("font_color",          Color(0.831, 0.773, 0.663))
	btn.add_theme_color_override("font_hover_color",    Color(1.0, 0.95, 0.80))
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.42, 0.38, 0.55))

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
	btn.add_theme_stylebox_override("disabled", disabled_style)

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
