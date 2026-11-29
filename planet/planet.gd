extends Area2D

class_name Planet

enum PlanetType {
	PLANET,
	PORTAL,
	TURRET,
	MOTHERSHIP
}

signal connecting_enter()
signal connecting_exit()
signal captured_by(old_faction: Faction, new_faction: Faction)

class PlanetFactionSoldierInfo:
	var soldiers: Array[Soldier] = [] # store soldiers of this faction on this planet by faction
	var soldier_count_label: Label = Label.new() # soldier count label for this faction on this planet

@export var master_faction: Faction = null
@export var radius: float
@export var soldier_limit: int = 50:
	set(value):
		soldier_limit = value
		$"Label".text = String.num_uint64(value)
	get:
		return soldier_limit
@export var spawn_cd: float = 1.0
@export var battle_speed: float = 1.0  # 每秒损耗系数（越大打得越快）
@export var type: PlanetType = PlanetType.PLANET

var mouse_enter: bool = false
var connecting: bool = false # for drawing connecting circle to hint the player that this planet is connecting
var id: int
# soldiers on this planet, grouped by faction, PlanetFactionSoldierInfo soldiers may be empty if all soldiers of that faction are dead, but the faction is still present on this planet
var soldiers_map: Dictionary[Faction, PlanetFactionSoldierInfo] 
var capture_progress: CaptureProgress
var battle_timer: Timer

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	capture_progress = $"CaptureProgress"
	var label: Label = $"Label"
	label.position.y = -radius - label.size.y - 10
	var soldiers_box: HBoxContainer = $"SoldiersBox"
	soldiers_box.position.y = radius + 10
	var capture_progress: ProgressBar = $"CaptureProgress"
	capture_progress.position.y = radius + 40
	battle_timer = Timer.new()
	battle_timer.wait_time = 1
	battle_timer.timeout.connect(_on_battle_tick)
	add_child(battle_timer)
	
	var shape:CircleShape2D = $"CollisionShape2D".shape
	shape.radius = radius + 10 # buffer
	reset()

func get_planet_under_mouse() -> Planet:
	var space: PhysicsDirectSpaceState2D = get_world_2d().direct_space_state
	var params := PhysicsPointQueryParameters2D.new()
	params.position = get_global_mouse_position()
	params.collide_with_areas = true
	params.collide_with_bodies = false
	for result in space.intersect_point(params, 8):
		var collider = result.collider
		if collider is Planet and collider != self:
			return collider
	return null

func _receive_soldiers(soldier: Soldier) -> void:
	if not soldiers_map.has(soldier.master_faction):
		print_debug("add new faction")
		# soldiers from new faction
		soldiers_map[soldier.master_faction] = PlanetFactionSoldierInfo.new()
		var faction_info: PlanetFactionSoldierInfo = PlanetFactionSoldierInfo.new()
		soldiers_map[soldier.master_faction] = faction_info
		# add label to show soldier number
		$"SoldiersBox".add_child(faction_info.soldier_count_label)
	
	# add soldier to map
	soldiers_map[soldier.master_faction].soldiers.push_back(soldier)
	# reparent soldier
	soldier.orbit_radius_x = self.radius + 30
	soldier.orbit_radius_y = self.radius + 30
	soldier.reparent(self.get_node(^"Soldiers"), true)
	_update_soldiers_information()

func _move_soldiers_to_target(operator: Faction, target: Planet) -> void:
	if target != null:
		_fly_soldiers(operator, target)
	pass

# add a parameter to indicate which faction's soldiers to fly
# only player soilders can be moved to other planets, so we only fly player soldiers
func _fly_soldiers(operator: Faction, target: Planet):
	if !soldiers_map.has(operator):
		print("no soldiers_map of this faction on this planet")
		return
	
	while !soldiers_map[operator].soldiers.is_empty():
		var soldier: Soldier = soldiers_map[operator].soldiers.pop_front();
		soldier.reparent(get_parent(), true)
		soldier._fly_to(target)
		_update_soldiers_information()
		#target._handle_attack_soldier(soldier, self)

# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	# _battle(delta)
	if soldiers_map.size() == 1 and soldiers_map.keys()[0] != master_faction:
		if not battle_timer.is_stopped():
			battle_timer.stop()
		battle_timer.stop()
		var spawn_timer: Timer = $"SpwanTimer"
		spawn_timer.stop()
		capture_progress.visible = true
		capture_progress._increase(capture_progress.step * soldiers_map.values()[0].soldiers.size(), soldiers_map.keys()[0])
	elif soldiers_map.size() > 1:
		if battle_timer.is_stopped():
			battle_timer.start()

func _on_battle_tick():
	if soldiers_map.size() <= 1:
		return
	
	# 1) 先统计各势力数量（不能在循环里改字典，先记下来）
	var counts: Dictionary = {}
	var total := 0
	for faction in soldiers_map:
		var c: int = soldiers_map[faction].soldiers.size()
		counts[faction] = c
		total += c

	# 2) 逐个势力结算损失
	var to_erase: Array[Faction] = []
	for faction in soldiers_map:
		var info: PlanetFactionSoldierInfo = soldiers_map[faction]
		var c: int = info.soldiers.size()
		if c <= 0:
			to_erase.append(faction)
			continue
		var enemy_total: int = total - c
		# 人越少掉得越快
		var loss_per_sec: float = battle_speed * enemy_total / float(c)
		var loss_count: int = max(loss_per_sec, 1)  # 这一秒掉几个，最少掉一个
		var loop_times = min(loss_count, c)
		for i in loop_times:
			var dead: Soldier = info.soldiers.pop_back()
			$"Soldiers".remove_child(dead)
			SoldiersPool.get_instance()._release_soldier(dead)
	
	for faction: Faction in to_erase:
		_remove_loser_faction(faction)

	# update soldiers information
	_update_soldiers_information()

	# 确保至少扣 1 点，避免两个兵力相差太大时完全不掉血
	# A = max(0, A - max(1, loss_A))
	# B = max(0, B - max(1, loss_B))
	

# func _battle(delta: float) -> void:
# 	if soldiers_map.size() < 2:
# 		return  # 场上只有一个势力，不战斗

# 	# 1) 先统计各势力数量（不能在循环里改字典，先记下来）
# 	var counts: Dictionary = {}
# 	var total := 0
# 	for faction in soldiers_map:
# 		var c: int = soldiers_map[faction].soldiers.size()
# 		counts[faction] = c
# 		total += c

# 	# 2) 逐个势力结算损失
# 	var to_erase: Array[Faction] = []
# 	for faction in soldiers_map:
# 		var info: PlanetFactionSoldierInfo = soldiers_map[faction]
# 		var c: int = counts[faction]
# 		if c <= 0:
# 			to_erase.append(faction)
# 			continue
# 		var enemy_total: int = total - c
# 		# 人越少掉得越快
# 		var loss_per_sec: float = battle_speed * enemy_total / float(c)
# 		var loss_count: int = int(loss_per_sec * delta)  # 这一帧掉几个
# 		for i in loss_count:
# 			var dead: Soldier = info.soldiers.pop_back()
# 			$"Soldiers".remove_child(dead)
# 			dead.queue_free()

# 	# 3) 打光的势力从 map 里清掉（否则 size() 一直≥2 会永远战斗）
# 	for faction in to_erase:
# 		_remove_loser_faction(faction)

# 	# 4) 刷新数量显示（顺带，数量只剩 1 个势力时会走你现有的 capture 逻辑）
# 	_update_soldiers_information()

func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, master_faction.color)

func start_spawn() -> void:
	if master_faction.state != Faction.State.NEUTRAL:
		var spawn_timer: Timer = $"SpwanTimer"
		if spawn_timer.is_stopped():
			spawn_timer.one_shot = false
			spawn_timer.start(spawn_cd)

func _on_spawn_timer_timeout() -> void:
	if master_faction._can_produce_soldier():
		var soldier: Soldier = SoldiersPool.get_instance()._get_soldier()
		soldier.initialize(self, master_faction)
		if not soldiers_map.has(master_faction):
			var faction_info: PlanetFactionSoldierInfo = PlanetFactionSoldierInfo.new()
			soldiers_map[master_faction] = faction_info
			$"SoldiersBox".add_child(faction_info.soldier_count_label)
		soldiers_map[master_faction].soldiers.push_back(soldier)
		$"Soldiers".add_child(soldier)
		soldier.position = Vector2(30, 30)
		soldier.orbit_radius_x = self.radius + 30
		soldier.orbit_radius_y = self.radius + 30
		master_faction._soldier_change(1)
		_update_soldiers_information()

func _input_event(viewport: Viewport, event: InputEvent, shape_idx: int) -> void:
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.is_pressed():
			if GlobalData.connecting_info.from == null:
				if soldiers_map.has(GlobalData.player_faction) && soldiers_map[GlobalData.player_faction].soldiers.size() > 0:
					connecting = true
					GlobalData.connecting_info.from = self
					connecting_enter.emit()
			else:
				GlobalData.connecting_info.from.connecting = false;
				GlobalData.connecting_info.from.connecting_exit.emit()
				GlobalData.connecting_info.to = self
				if GlobalData.connecting_info.from != self:
					GlobalData.connecting_info.from._move_soldiers_to_target(GlobalData.player_faction, GlobalData.connecting_info.to)
				GlobalData.connecting_info.clear()
		
			
func _start_capture(faction: Faction) -> void:
	#_captured(faction)
	pass

func _captured(faction: Faction) -> void:
	capture_progress.visible = false
	captured_by.emit(faction)
	master_faction.max_soldier_count -= self.soldier_limit
	faction.max_soldier_count += self.soldier_limit
	master_faction = faction
	reset()
	queue_redraw()
	pass
	
func reset() -> void:
	start_spawn()
	if master_faction.state == Faction.State.PLAYER:
		connect("mouse_entered", _player_on_mouse_entered)
		connect("mouse_exited", _player_on_mouse_exited)

func _player_on_mouse_entered() -> void:
	mouse_enter = true

func _player_on_mouse_exited() -> void:
	mouse_enter = false

# 需要实现soldier缓慢销毁后这个函数才有用
func _update_soldiers_information() -> void:
	# update soldier count label for each faction and add label to the SoldiersBox if not already added
	for faction in soldiers_map:
		var faction_info: PlanetFactionSoldierInfo = soldiers_map[faction]
		faction_info.soldier_count_label.text = String.num_uint64(faction_info.soldiers.size())
		faction_info.soldier_count_label.modulate = faction.color


func _on_capture_progress_progress_max(faction: Faction) -> void:
	_captured(faction)
	
func _remove_loser_faction(loser: Faction) -> void:
	$"SoldiersBox".remove_child(soldiers_map[loser].soldier_count_label)
	soldiers_map.erase(loser)

func _on_body_entered(body: Node2D) -> void:
	if body is not Soldier:
		return;
	
	var soldier: Soldier = body as Soldier
	if soldier.state != Soldier.SoldierState.MOVING:
		return
		
	if soldier.target_planet != self:
		return
	
	soldier._stand_by()
	call_deferred("_receive_soldiers", soldier)
	
func _soldier_died(soldier: Soldier) -> void:
	if soldiers_map.has(soldier.master_faction):
		var faction_info: PlanetFactionSoldierInfo = soldiers_map[soldier.master_faction]
		if soldier in faction_info.soldiers:
			faction_info.soldiers.erase(soldier)
			_update_soldiers_information()
