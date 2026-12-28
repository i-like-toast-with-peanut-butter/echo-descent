extends RefCounted
## Pure ground-surface query for the generated facility (footstep material feedback).
## Zones are recorded by FacilityGenerator.build_geometry() from the actual seeded geometry:
##   puddles    : PackedVector3Array of (x, z, radius) - visual disc radius * 0.9
##   drains     : Array of {axis_x, cx, cz, half_len, half_width} for corridor floor drains
##   metal_rects: Array of {cx, cz, hx, hz} for metal-decked hero rooms (reactor_hall, lift_bay)
## Precedence: water puddle > metal (drain / metal-decked hero room) > concrete. Out of the
## facility bounds -> concrete. No per-call heap allocations (loops + value types only).

const SURFACE_CONCRETE := "concrete"
const SURFACE_METAL := "metal"
const SURFACE_WATER := "water"


static func surface_at(world_pos: Vector3, puddles: PackedVector3Array, drains: Array, metal_rects: Array, bounds: Rect2) -> String:
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return SURFACE_CONCRETE
	var px: float = world_pos.x
	var pz: float = world_pos.z
	if px < bounds.position.x or px > bounds.position.x + bounds.size.x or pz < bounds.position.y or pz > bounds.position.y + bounds.size.y:
		return SURFACE_CONCRETE
	# 1) Water puddles override metal and concrete.
	for i in puddles.size():
		var p: Vector3 = puddles[i]
		var dx: float = px - p.x
		var dz: float = pz - p.y
		if dx * dx + dz * dz <= p.z * p.z:
			return SURFACE_WATER
	# 2) Corridor centreline drain strips (metal grating).
	for i in drains.size():
		var d: Dictionary = drains[i]
		var dx2: float = px - float(d["cx"])
		var dz2: float = pz - float(d["cz"])
		var hl: float = float(d["half_len"])
		var hw: float = float(d["half_width"])
		if bool(d["axis_x"]):
			if absf(dx2) <= hl and absf(dz2) <= hw:
				return SURFACE_METAL
		else:
			if absf(dz2) <= hl and absf(dx2) <= hw:
				return SURFACE_METAL
	# 3) Metal-decked hero room rects (industrial deck plating).
	for i in metal_rects.size():
		var r: Dictionary = metal_rects[i]
		if absf(px - float(r["cx"])) <= float(r["hx"]) and absf(pz - float(r["cz"])) <= float(r["hz"]):
			return SURFACE_METAL
	return SURFACE_CONCRETE
