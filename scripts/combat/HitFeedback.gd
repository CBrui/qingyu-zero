class_name HitFeedback
extends RefCounted
## 命中反馈：按目标材质区分打击感。
##   metal（无人机 / 泄能节点）—— 金属脆响 + 火花 + 轻微压缩
##   flesh（污染浮游体 / 暴露母巢）—— 湿润砍肉声 + 绿色溅射 + 明显挤压/击退
##   heavy（过载电容兽）—— 重击闷响 + 装甲金属音 + 橙色火花 + 冲击环
##   shield（母巢护盾）—— 交给 NestBoss 现有护盾反馈
## 武器差异：标准工具 / 脉冲切割刃（电弧）/ 高压电矛（穿透电光）/ 净化重锤（冲击波）

static func play(target: Node, damage: int, is_crit: bool = false, source: Node = null, weapon_id: String = "") -> void:
	if target == null or not is_instance_valid(target):
		return
	var kind: String = _kind_of(target)
	if kind == "shield":
		return
	var dir := Vector3.ZERO
	if source != null and is_instance_valid(source) and source is Node3D and target is Node3D:
		dir = (target as Node3D).global_position - (source as Node3D).global_position
		dir.y = 0.0
		dir = dir.normalized() if dir.length() > 0.001 else Vector3.ZERO
	var weight: float = _weapon_weight(weapon_id)
	var crit_mul: float = 1.35 if is_crit else 1.0
	var pos: Vector3 = _hit_point(target)
	var parent: Node = target.get_parent()
	if parent == null:
		parent = target
	_vfx(parent, pos, kind, weight, is_crit, weapon_id, dir)
	_sfx(kind, weapon_id, is_crit, weight)
	if target.has_method("apply_hit_reaction"):
		target.call("apply_hit_reaction", kind, dir, _knockback(kind, target, weight) * crit_mul, is_crit)
	if source != null and is_instance_valid(source) and source.has_method("add_camera_shake"):
		var dmg_scale: float = clampf(0.65 + float(damage) / 45.0, 0.65, 1.35)
		source.call("add_camera_shake", _shake(kind, weight) * crit_mul * dmg_scale)


static func parry(pos: Vector3, weapon_id: String, source: Node) -> void:
	## 弹反反馈：武器强调色火花 + 冲击环 + 清脆金属/电流声
	if source == null or not is_instance_valid(source):
		return
	var parent: Node = source.get_parent()
	if parent == null:
		return
	var accent: Color = _weapon_color(weapon_id)
	_spawn_sparks(parent, pos, accent, 10, 1.15, 1.0, false)
	_spawn_shockwave(parent, pos, accent, 0.35, 2.2, 0.2)
	AudioManager.play_sfx_global("blade_hit", -1.0, 1.32)
	AudioManager.play_sfx_global("zap", -7.0, 1.25)
	if source.has_method("add_camera_shake"):
		source.call("add_camera_shake", 0.22)


static func _kind_of(target: Node) -> String:
	if target is EnergyNode:
		return "metal"
	var eid_v: Variant = target.get("enemy_id")
	var eid: String = String(eid_v) if eid_v != null else ""
	match eid:
		"drone":
			return "metal"
		"wisp":
			return "flesh"
		"capacitor_beast":
			return "heavy"
		"nest_boss":
			var st_v: Variant = target.get("state")
			if st_v != null and String(st_v) == "SHIELDED":
				return "shield"
			return "flesh"
	return "metal"


static func _weapon_weight(weapon_id: String) -> float:
	match weapon_id:
		"purify_hammer":
			return 1.45
		"overload_spear":
			return 0.8
		"pulse_blade":
			return 1.0
		"standard_tool":
			return 0.9
		"purify_pulse":
			return 1.1
		"arc_aoe":
			return 0.7
	return 1.0


static func _weapon_color(weapon_id: String) -> Color:
	match weapon_id:
		"pulse_blade":
			return Color(0.35, 0.9, 1.0)
		"overload_spear":
			return Color(0.65, 0.92, 1.0)
		"purify_hammer":
			return Color(1.0, 0.75, 0.32)
		"purify_pulse":
			return Color(0.45, 0.95, 1.0)
		_:
			return Color(1.0, 0.82, 0.38)


static func _knockback(kind: String, target: Node, weight: float) -> float:
	if String(target.get("enemy_id")) == "nest_boss":
		return 0.0
	match kind:
		"metal":
			return 2.2 * weight
		"flesh":
			return 2.8 * weight
		"heavy":
			return 0.7 * weight
	return 1.5 * weight


static func _shake(kind: String, weight: float) -> float:
	match kind:
		"metal":
			return 0.35 * weight
		"flesh":
			return 0.45 * weight
		"heavy":
			return 0.80 * weight
	return 0.4 * weight


static func _hit_point(target: Node) -> Vector3:
	if target.has_method("get_hit_center"):
		return target.call("get_hit_center")
	if target is Node3D:
		return (target as Node3D).global_position + Vector3(0, 1.2, 0)
	return Vector3.ZERO


static func _sfx(kind: String, weapon_id: String, is_crit: bool, _weight: float) -> void:
	var p: float = randf_range(0.94, 1.06)
	var w: float = 1.0
	match weapon_id:
		"purify_hammer":
			w = 0.84
		"pulse_blade":
			w = 1.08
		"overload_spear":
			w = 1.16
		"standard_tool":
			w = 0.98
		_:
			w = 1.0
	var c: float = 1.06 if is_crit else 1.0
	var boost: float = 1.0 if is_crit else 0.0
	match kind:
		"metal":
			AudioManager.play_sfx_global("hit_metal", -2.0 + boost, p * w * 1.04 * c)
			AudioManager.play_sfx_global("blade_hit", -8.0, p * w * 1.16)
		"flesh":
			AudioManager.play_sfx_global("hit_soft", -1.0 + boost, p * w * 0.86 * c)
			AudioManager.play_sfx_global("blade_hit", -6.0, p * w * 0.92)
		"heavy":
			AudioManager.play_sfx_global("hit_heavy", -1.0 + boost, p * w * 0.86)
			AudioManager.play_sfx_global("hit_metal", -5.0, p * w * 0.78)
	# 武器专属叠层：重锤沉闷、电刃/电矛带电流声
	if weapon_id == "purify_hammer":
		AudioManager.play_sfx_global("hit_medium", -4.5, p * 0.82)
	elif weapon_id == "pulse_blade":
		AudioManager.play_sfx_global("zap", -10.0, p * 1.25)
	elif weapon_id == "overload_spear":
		AudioManager.play_sfx_global("zap", -6.5, p * 1.45)


# =====================================================================
# 命中特效
# =====================================================================

static func _vfx(parent: Node, pos: Vector3, kind: String, weight: float, is_crit: bool, weapon_id: String, dir: Vector3) -> void:
	var accent: Color = _weapon_color(weapon_id)
	match kind:
		"metal":
			_spawn_sparks(parent, pos, accent, 7, 1.0, weight, is_crit)
		"flesh":
			_spawn_flesh(parent, pos, is_crit, accent)
		"heavy":
			_spawn_sparks(parent, pos, accent, 12, 1.45, weight, is_crit)
			_spawn_shockwave(parent, pos, Color(1.0, 0.6, 0.25), 0.55, 2.6, 0.28)

	# 武器专属命中特效
	if weapon_id == "purify_hammer":
		if kind != "heavy":
			_spawn_shockwave(parent, pos, Color(1.0, 0.7, 0.3), 0.5, 2.6, 0.26)
	elif weapon_id == "pulse_blade":
		_spawn_shockwave(parent, pos, Color(0.35, 0.9, 1.0), 0.3, 2.0, 0.18)
	elif weapon_id == "overload_spear":
		_spawn_lance(parent, pos, dir, Color(0.65, 0.92, 1.0), is_crit)


static func _mat(color: Color, emission: float = 2.0, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = emission
	return m


static func _spawn_sparks(parent: Node, pos: Vector3, color: Color, amount: int, reach: float, weight: float, is_crit: bool) -> void:
	var root := Node3D.new()
	root.name = "HitSparks"
	parent.add_child(root)
	root.global_position = pos

	var mat := _mat(color, 2.4)
	var count: int = amount + (4 if is_crit else 0)
	for i in count:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, randf_range(0.18, 0.42), 0.05)
		bm.material = mat
		mi.mesh = bm
		mi.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		root.add_child(mi)
		var ang: float = randf() * TAU
		var elev: float = randf_range(0.15, 0.95)
		var dir: Vector3 = Vector3(cos(ang), elev, sin(ang)).normalized()
		var dist: float = reach * randf_range(0.6, 1.4) * (1.2 if is_crit else 1.0) * (0.85 + weight * 0.2)
		var tw := root.create_tween()
		tw.set_parallel(true)
		tw.tween_property(mi, "position", dir * dist, 0.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(mi, "scale", Vector3.ZERO, 0.24)
		tw.tween_property(mi, "rotation", mi.rotation + Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4)), 0.24)

	var flash := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.32
	sm.height = 0.64
	sm.material = mat
	flash.mesh = sm
	root.add_child(flash)
	var ftw := root.create_tween()
	ftw.set_parallel(true)
	ftw.tween_property(flash, "scale", Vector3.ONE * (1.9 + weight * 0.5), 0.1).set_ease(Tween.EASE_OUT)
	ftw.tween_property(mat, "albedo_color:a", 0.0, 0.18)
	var free_tw := root.create_tween()
	free_tw.tween_interval(0.32)
	free_tw.tween_callback(root.queue_free)


static func _spawn_flesh(parent: Node, pos: Vector3, is_crit: bool, weapon_accent: Color = Color(0.7, 1.0, 0.55)) -> void:
	var root := Node3D.new()
	root.name = "HitFlesh"
	parent.add_child(root)
	root.global_position = pos

	# 砍击弧光：绿色血肉 + 当前武器的强调色
	var slash_color: Color = weapon_accent.lerp(Color(0.7, 1.0, 0.55), 0.4)
	var slash_mat := _mat(slash_color, 2.2, 0.85)
	var slash := MeshInstance3D.new()
	var sbm := BoxMesh.new()
	sbm.size = Vector3(0.06, 0.9, 1.7)
	sbm.material = slash_mat
	slash.mesh = sbm
	slash.rotation = Vector3(0, randf_range(-0.6, 0.6), randf_range(-0.6, 0.6))
	root.add_child(slash)
	var stw := root.create_tween()
	stw.set_parallel(true)
	stw.tween_property(slash, "scale", Vector3(1.0, 1.15, 1.25), 0.09).set_ease(Tween.EASE_OUT)
	stw.tween_property(slash_mat, "albedo_color:a", 0.0, 0.18)

	# 污染凝胶溅射（绿 / 紫）
	var goo_mats: Array[StandardMaterial3D] = [
		_mat(Color(0.35, 0.8, 0.3), 1.4, 0.9),
		_mat(Color(0.58, 0.35, 0.78), 1.4, 0.9),
	]
	var count: int = 9 + (4 if is_crit else 0)
	for i in count:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = randf_range(0.06, 0.14)
		sm.height = sm.radius * 2.0
		sm.material = goo_mats[i % goo_mats.size()]
		mi.mesh = sm
		root.add_child(mi)
		var ang: float = randf() * TAU
		var elev: float = randf_range(0.1, 0.8)
		var dir: Vector3 = Vector3(cos(ang), elev, sin(ang)).normalized()
		var dist: float = randf_range(0.7, 1.5) * (1.2 if is_crit else 1.0)
		var tw := root.create_tween()
		tw.set_parallel(true)
		tw.tween_property(mi, "position", dir * dist, 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tw.tween_property(mi, "scale", Vector3.ZERO, 0.36)

	# 地面污染溅斑
	var splat := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.45
	cm.bottom_radius = 0.45
	cm.height = 0.02
	var splat_mat := _mat(Color(0.32, 0.65, 0.25), 0.8, 0.55)
	cm.material = splat_mat
	splat.mesh = cm
	parent.add_child(splat)
	splat.global_position = Vector3(pos.x, 0.04, pos.z)
	splat.scale = Vector3(0.3, 1.0, 0.3)
	var ptw := splat.create_tween()
	ptw.set_parallel(true)
	ptw.tween_property(splat, "scale", Vector3(1.4, 1.0, 1.4), 0.25).set_ease(Tween.EASE_OUT)
	ptw.tween_property(splat_mat, "albedo_color:a", 0.0, 0.9)
	ptw.chain().tween_callback(splat.queue_free)

	var free_tw := root.create_tween()
	free_tw.tween_interval(0.45)
	free_tw.tween_callback(root.queue_free)


static func _spawn_lance(parent: Node, pos: Vector3, dir: Vector3, color: Color, is_crit: bool) -> void:
	## 高压电矛：沿攻击方向拉出细长电光，强调“刺入 / 穿透”而非重锤的扩散冲击
	var root := Node3D.new()
	root.name = "HitLance"
	parent.add_child(root)
	root.global_position = pos
	var mat := _mat(color, 2.8, 0.9)
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.06, 0.06, 2.0 if is_crit else 1.6)
	bm.material = mat
	beam.mesh = bm
	root.add_child(beam)
	if dir.length() > 0.01:
		root.look_at(root.global_position + dir, Vector3.UP)
	root.scale = Vector3(1.0, 1.0, 0.45)
	var tw := root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(root, "scale", Vector3(1.0, 1.0, 1.15), 0.08).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.18)
	var free_tw := root.create_tween()
	free_tw.tween_interval(0.22)
	free_tw.tween_callback(root.queue_free)


static func _spawn_shockwave(parent: Node, pos: Vector3, color: Color, radius: float, scale_to: float, duration: float) -> void:
	var ring := MeshInstance3D.new()
	ring.name = "HitShockwave"
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = 0.05
	var mat := _mat(color, 1.8, 0.55)
	cm.material = mat
	ring.mesh = cm
	parent.add_child(ring)
	ring.global_position = Vector3(pos.x, 0.06, pos.z)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(scale_to, 1.0, scale_to), duration).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(mat, "albedo_color:a", 0.0, duration)
	tw.chain().tween_callback(ring.queue_free)
