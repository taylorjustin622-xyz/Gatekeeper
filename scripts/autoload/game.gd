## Global run state: the player's party, inventory and owned species.
extends Node

const Rng = preload("res://scripts/core/rng.gd")

var rng = Rng.new()
var party: Array = []
var farm: Array = []
var inventory := {"herb": 5, "jerky": 3, "antidote": 2}
var owned_species: Dictionary = {}
var gold := 0
