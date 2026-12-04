class_name NightmarePatrolConfig
extends Resource
## Parameters authored in nightmare_rules.tres. Each game receives its own rules and caches.
@export var cadence: float
@export var unseen_delay: float
@export var horizontal_margin: float
@export var teleport_chance: float
@export var ability_chance: float
@export var transfer_chance: float
@export var ability_duration: float
@export var teleport_cooldown: float
@export var chase_min_metres: float
@export var chase_tolerance_metres: float
@export var haste_enabled: bool
@export var quiet_enabled: bool
@export var memory_enabled: bool
@export var intercept_enabled: bool


func make_rules(space: CampusSpace) -> NightmarePatrol:
	var rules := NightmarePatrol.new(space)
	rules.cadence = cadence
	rules.unseen_delay = unseen_delay
	rules.horizontal_margin = horizontal_margin
	rules.teleport_chance = teleport_chance
	rules.ability_chance = ability_chance
	rules.transfer_chance = transfer_chance
	rules.ability_duration = ability_duration
	rules.teleport_cooldown = teleport_cooldown
	rules.chase_min_metres = chase_min_metres
	rules.chase_tolerance_metres = chase_tolerance_metres
	rules.haste_enabled = haste_enabled
	rules.quiet_enabled = quiet_enabled
	rules.memory_enabled = memory_enabled
	rules.intercept_enabled = intercept_enabled
	return rules
