## Tooltip flottant qui suit la souris et affiche un nom de région.
## Créé programmatiquement par MapManager — pas de .tscn nécessaire.
class_name Tooltip
extends Control

const OFFSET := Vector2(14.0, -8.0)  # décalage par rapport au curseur

var _panel: PanelContainer
var _label: Label
var _tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.visible = false

	# Style du panel
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.18, 0.18, 0.88)
	style.border_width_left   = 1
	style.border_width_right  = 1
	style.border_width_top    = 1
	style.border_width_bottom = 1
	style.border_color = Color(0.831, 0.773, 0.663, 0.6)  # beige
	style.corner_radius_top_left     = 4
	style.corner_radius_top_right    = 4
	style.corner_radius_bottom_left  = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left   = 10
	style.content_margin_right  = 10
	style.content_margin_top    = 5
	style.content_margin_bottom = 5
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	_label = Label.new()
	_label.add_theme_color_override("font_color", Color(0.831, 0.773, 0.663))
	_label.add_theme_font_size_override("font_size", 15)
	_panel.add_child(_label)


func _process(_delta: float) -> void:
	if _panel.visible:
		var mouse := get_viewport().get_mouse_position()
		var pos := mouse + OFFSET
		# Garde le tooltip dans la fenêtre
		pos.x = clampf(pos.x, 0.0, get_viewport_rect().size.x - _panel.size.x)
		pos.y = clampf(pos.y, 0.0, get_viewport_rect().size.y - _panel.size.y)
		_panel.position = pos


func show_tooltip(text: String) -> void:
	_label.text = text
	_panel.visible = true
	_panel.modulate.a = 0.0
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_panel, "modulate:a", 1.0, 0.15)


func hide_tooltip() -> void:
	if not _panel.visible:
		return
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_panel, "modulate:a", 0.0, 0.1)
	_tween.tween_callback(func(): _panel.visible = false)
