## Barre d'info en haut de l'écran — affiche les statistiques mondiales en style jeu de gestion.
## Appelée par MapManager après le chargement des données.
class_name InfoBar
extends CanvasLayer

@onready var _countries_value:  Label = $Bar/Margin/HBox/CountriesBlock/Value
@onready var _pop_value:        Label = $Bar/Margin/HBox/PopBlock/Value
@onready var _continents_value: Label = $Bar/Margin/HBox/ContinentsBlock/Value


func set_stats(country_count: int, total_pop: int, continent_count: int) -> void:
	_countries_value.text  = str(country_count)
	_pop_value.text        = _format_pop(total_pop)
	_continents_value.text = str(continent_count)


static func _format_pop(pop: int) -> String:
	if pop >= 1_000_000_000:
		return "%.1f Md" % (pop / 1_000_000_000.0)
	elif pop >= 1_000_000:
		return "%.1f M" % (pop / 1_000_000.0)
	elif pop >= 1_000:
		return "%d k" % int(pop / 1000.0)
	return str(pop)
