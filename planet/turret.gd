extends "res://planet/planet.gd"

@export var attack_timer: Timer
@export var attack_radius: int = 100
var ready_to_attack: bool = true

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	super._ready()
	type = PlanetType.TURRET
	var attack_area: Area2D = $"AttackArea"
	attack_area.get_node("CollisionShape2D").shape.radius = attack_radius
	attack_area.connect("body_entered", Callable(self, "_on_attack_area_body_entered"))
	attack_timer = Timer.new()
	add_child(attack_timer)
	attack_timer.wait_time = 2.5
	attack_timer.connect("timeout", Callable(self, "_on_attack_timer_timeout"))
	attack_timer.start()


# turret do not spawn soldiers, but can be used to connect planets and transfer soldiers between planets
func start_spawn() -> void:
	pass

func _draw() -> void:
	super._draw()
	draw_circle(Vector2.ZERO, attack_radius, master_faction.color, false)

func _on_attack_timer_timeout() -> void:
	ready_to_attack = true

func _on_attack_area_body_entered(body: Node) -> void:
	if master_faction == null:
		return
	
	if master_faction.state == Faction.State.NEUTRAL:
		return

	if body is not Soldier:
		return

	var soldier: Soldier = body as Soldier
	if soldier.faction != master_faction && ready_to_attack:
		ready_to_attack = false
		soldier.reparent.call_deferred(self)
		SoldiersPool.get_instance()._release_soldier(soldier)
		remove_child.call_deferred(soldier)
		attack_timer.start()
