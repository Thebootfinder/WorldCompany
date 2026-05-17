## Singleton global — transmet les données entre scènes sans couplage fort.
## Accès : GameState.current_country (Dictionary) depuis n'importe quelle scène.
extends Node

## Pays sélectionné pour la scène CountryDetail (double-clic depuis le globe).
## Contient les clés : name, continent, subregion, capital, population, polygons, centroid.
var current_country: Dictionary = {}
## Polygone spécifique cliqué (double-clic) — liste de [lon, lat] paires.
## Permet à CountryDetail d'afficher uniquement l'entité géographique cliquée.
var clicked_polygon_raw: Array = []
## Nom de l'unité géographique cliquée (ex : "Corse" pour un clic sur la Corse).
## Vide si les données JSON n'ont pas de champ polygon_names.
var clicked_polygon_name: String = ""
