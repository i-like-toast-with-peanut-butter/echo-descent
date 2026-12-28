extends RefCounted
## Shared solid world-collision specs/builders for Level-owned interactables (HubTerminal, SupplyCache).
## Pure static, no autoload/scene-tree dependency: hub_terminal.gd / supply_cache.gd and
## tests/test_level.gd share the exact same box sizes + centres.
##
## Convention (matches CoopConsole): the interactable Area3D stays layer 2 with its generous
## interact box; a child StaticBody3D `SolidBody` carries layer bits WORLD|INTERACT (1 + 2 = 3)
## and mask 0, with a `SolidShape` CollisionShape3D/BoxShape3D. Layer 1 blocks CharacterBody3D
## movement (player mask world|door, enemy masks world); layer 2 keeps the child body pickable by
## the player's interaction ray, which resolves the hit to the parent interactable.

const SOLID_LAYER := GameConfig.COLLISION_WORLD | GameConfig.COLLISION_INTERACT

## Box specs matched to art-pack footprints (resting on the floor at y=0; never include the
## FloorMarker strip). terminal_hub / terminal_vending at art scale 1.04; override_panel mounted
## on its steel post at z=0.16. Values stay within the kiosk / override footprint envelopes.
const HUB_TERMINAL_SPECS := {
	# terminal_hub.glb @1.04: bounds x -0.63..0.67, y 0..1.83, z -0.42..0.45 (1.30 x 1.83 x 0.87)
	"terminal_hub": {"size": Vector3(1.14, 1.92, 0.80), "center": Vector3(0.0, 0.96, 0.03)},
	# terminal_vending.glb @1.04: bounds x -0.59..0.56, y 0..2.07, z -0.50..0.53 (1.15 x 2.07 x 1.02)
	"terminal_vending": {"size": Vector3(1.12, 1.98, 0.82), "center": Vector3(0.0, 0.99, 0.03)},
	# override_panel on post: panel/base/post span ~0.56 wide, 0..2.15 tall, z -0.20..0.33
	"override_panel": {"size": Vector3(0.78, 1.94, 0.50), "center": Vector3(0.0, 0.97, 0.12)},
}

## supply_cache.glb @1.12 (cache crate visual scale): bounds x -0.62..0.62, y 0..0.91,
## z -0.53..0.49; the lid swing is non-colliding, the crate body blocks walking.
const SUPPLY_CACHE_SPEC := {"size": Vector3(1.12, 0.88, 0.94), "center": Vector3(0.0, 0.44, -0.02)}


static func hub_terminal_model_id(terminal_type: String) -> String:
	match terminal_type:
		"vending":
			return "terminal_vending"
		"host_override":
			return "override_panel"
		_:
			return "terminal_hub"


static func hub_terminal_spec(terminal_type: String) -> Dictionary:
	return HUB_TERMINAL_SPECS[hub_terminal_model_id(terminal_type)]


static func supply_cache_spec() -> Dictionary:
	return SUPPLY_CACHE_SPEC


## Builds the child `SolidBody` (layer 3, mask 0) + `SolidShape` under `owner_node`.
static func build_solid_body(owner_node: Node3D, size: Vector3, center: Vector3) -> StaticBody3D:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.name = "SolidShape"
	shape.shape = box
	shape.position = center
	var body := StaticBody3D.new()
	body.name = "SolidBody"
	body.collision_layer = SOLID_LAYER
	body.collision_mask = 0
	body.add_child(shape)
	if owner_node != null:
		owner_node.add_child(body)
	return body
