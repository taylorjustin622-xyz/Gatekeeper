## Global game data (species, skills, items), loaded once at startup.
extends Node

const DB = preload("res://scripts/core/data_db.gd")

var db = DB.new()

func _ready() -> void:
	db.load_all()
