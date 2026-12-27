class_name ItemDatabase
extends RefCounted
## Static catalog of every item in Echo Descent (ROADMAP §5.8).
##
## Entry schema (returned as deep copies so callers can never mutate the catalog):
##   {id, name, description, color: Color, stackable: bool, max_stack: int,
##    usable: bool, auto_bank: bool, use_kind: String, slot_priority: int}
##
## use_kind values consumed by PlayerController:
##   toggle_flashlight | battery | stun | motion_sensor | none_currency |
##   none_power_cell | none_keycard | none_walkie

const ITEM_ORDER: Array[String] = [
	"flashlight",
	"walkie_talkie",
	"battery_pack",
	"power_cell",
	"keycard",
	"stun_baton",
	"motion_sensor",
	"research_data",
	"scrap",
]

const DEFAULT_CURRENCY_AMOUNTS := {
	"research_data": 20,
	"scrap": 8,
}

const ITEMS := {
	"flashlight": {
		"id": "flashlight",
		"name": "Flashlight",
		"description": "Standard-issue hand lamp with a warm halogen beam. Press F or use it from the hotbar to toggle. Burns 0.5% battery per second; recharges with a battery pack.",
		"color": Color(0.98, 0.9, 0.55, 1.0),
		"stackable": false,
		"max_stack": 1,
		"usable": true,
		"auto_bank": false,
		"use_kind": "toggle_flashlight",
		"slot_priority": 100,
	},
	"walkie_talkie": {
		"id": "walkie_talkie",
		"name": "Walkie-Talkie",
		"description": "Short-range radio handset. Use it (Left Click) to switch the radio ON or OFF. While ON it monitors the global radio channel and slowly drains its own charge (about 0.3% per second); hold V while the Walkie-Talkie is the equipped hotbar item to reply. The radio stays powered while carried even if another item is selected, but you can only transmit while it is ON, charged and held in hand.",
		"color": Color(0.36, 0.78, 0.48, 1.0),
		"stackable": false,
		"max_stack": 1,
		"usable": false,
		"auto_bank": false,
		"use_kind": "none_walkie",
		"slot_priority": 90,
	},
	"battery_pack": {
		"id": "battery_pack",
		"name": "Battery Pack",
		"description": "A sealed cell pack for the suit lamp and radio. Use it to restore 60% of your flashlight's maximum battery and, if you carry a Walkie-Talkie, +25 charge to the handset. Stacks up to 3.",
		"color": Color(1.0, 0.72, 0.22, 1.0),
		"stackable": true,
		"max_stack": 3,
		"usable": true,
		"auto_bank": false,
		"use_kind": "battery",
		"slot_priority": 50,
	},
	"power_cell": {
		"id": "power_cell",
		"name": "Power Cell",
		"description": "A heavy, humming energy cell marked with hazard stripes. Carry these to the Airlock Elevator and insert them to power it. Stacks up to 2.",
		"color": Color(0.25, 0.92, 0.95, 1.0),
		"stackable": true,
		"max_stack": 2,
		"usable": false,
		"auto_bank": false,
		"use_kind": "none_power_cell",
		"slot_priority": 40,
	},
	"keycard": {
		"id": "keycard",
		"name": "Keycard",
		"description": "A magnetically striped access card stamped with a crate sigil. Consumed to open a Supply Cache. One card, one cache — choose wisely.",
		"color": Color(0.3, 0.86, 1.0, 1.0),
		"stackable": false,
		"max_stack": 1,
		"usable": false,
		"auto_bank": false,
		"use_kind": "none_keycard",
		"slot_priority": 30,
	},
	"stun_baton": {
		"id": "stun_baton",
		"name": "Stun Baton",
		"description": "A security-issue shock rod with a crackling arc. Use it to stun the nearest enemy in a 2.4 m forward cone for 5 seconds. 1 second cooldown between swings.",
		"color": Color(0.85, 0.45, 1.0, 1.0),
		"stackable": false,
		"max_stack": 1,
		"usable": true,
		"auto_bank": false,
		"use_kind": "stun",
		"slot_priority": 70,
	},
	"motion_sensor": {
		"id": "motion_sensor",
		"name": "Motion Sensor",
		"description": "A palm-sized proximity tracker. Use it to consume one and reveal enemy movement as HUD pings within 16 m for 25 seconds.",
		"color": Color(0.45, 1.0, 0.66, 1.0),
		"stackable": false,
		"max_stack": 1,
		"usable": true,
		"auto_bank": false,
		"use_kind": "motion_sensor",
		"slot_priority": 60,
	},
	"research_data": {
		"id": "research_data",
		"name": "Research Data",
		"description": "Encrypted research fragments on a cracked datapad. Picking it up banks its value straight into the team's Research pool — spend it at the Airlock vending terminal. Never takes a hotbar slot.",
		"color": Color(0.4, 0.72, 1.0, 1.0),
		"stackable": true,
		"max_stack": 99,
		"usable": false,
		"auto_bank": true,
		"use_kind": "none_currency",
		"slot_priority": 10,
	},
	"scrap": {
		"id": "scrap",
		"name": "Scrap",
		"description": "Stripped alloy, wiring and salvage. Picking it up banks its value straight into the team's Scrap pool — recycle 5 Scrap into 12 Research Data at the Airlock vending terminal. Never takes a hotbar slot.",
		"color": Color(0.72, 0.66, 0.55, 1.0),
		"stackable": true,
		"max_stack": 99,
		"usable": false,
		"auto_bank": true,
		"use_kind": "none_currency",
		"slot_priority": 5,
	},
}


static func has_item_id(id: String) -> bool:
	return ITEMS.has(id)


static func get_item(id: String) -> Dictionary:
	if not ITEMS.has(id):
		return {}
	var entry: Dictionary = ITEMS[id]
	return entry.duplicate(true)


static func all_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in ITEM_ORDER:
		if ITEMS.has(id):
			out.append(get_item(id))
	return out


static func item_ids() -> PackedStringArray:
	return PackedStringArray(ITEM_ORDER)


## Currency kind ("research" | "scrap") for an auto-bank item; "" for normal items.
static func get_currency_kind(id: String) -> String:
	if id == "research_data":
		return "research"
	if id == "scrap":
		return "scrap"
	return ""


## Pickup value for an auto-bank item. The world-item count IS the currency amount;
## when count <= 0 the catalog default is used (20 Research Data / 8 Scrap).
static func get_currency_amount(id: String, count: int = 1) -> int:
	if get_currency_kind(id) == "":
		return 0
	if count > 0:
		return count
	return int(DEFAULT_CURRENCY_AMOUNTS.get(id, 0))


static func is_auto_bank(id: String) -> bool:
	if not ITEMS.has(id):
		return false
	var entry: Dictionary = ITEMS[id]
	return bool(entry.get("auto_bank", false))
