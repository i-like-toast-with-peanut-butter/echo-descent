class_name InventoryComponent
extends Node
## 4-slot hotbar inventory (ROADMAP §5.9).
##
## Entries are `{id: String, count: int}` dictionaries, or null for an empty slot.
## Stacking rules come from ItemDatabase (max_stack / stackable / auto_bank).
## Auto-bank currency items (research_data, scrap) are never stored in slots.

signal changed
signal slot_changed(index: int, item: Dictionary)

const SLOT_COUNT := 4

var slots: Array = [null, null, null, null]


func _init() -> void:
	slots = [null, null, null, null]


# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

func _is_valid_index(index: int) -> bool:
	return index >= 0 and index < slots.size()


## Returns a copy of the slot entry, or {} for an empty / invalid slot.
func get_slot(index: int) -> Dictionary:
	if not _is_valid_index(index):
		return {}
	var entry = slots[index]
	if entry is Dictionary and not (entry as Dictionary).is_empty():
		return (entry as Dictionary).duplicate(true)
	return {}


func has_item(item_id: String) -> bool:
	return count_item(item_id) > 0


func count_item(item_id: String) -> int:
	if item_id == "":
		return 0
	var total := 0
	for i in slots.size():
		var entry = slots[i]
		if entry is Dictionary and str((entry as Dictionary).get("id", "")) == item_id:
			total += int((entry as Dictionary).get("count", 0))
	return total


func first_slot_of(item_id: String) -> int:
	if item_id == "":
		return -1
	for i in slots.size():
		var entry = slots[i]
		if entry is Dictionary and str((entry as Dictionary).get("id", "")) == item_id:
			return i
	return -1


## True when `count` units of `item_id` can be fully added without dropping any.
func can_add(item_id: String, count: int = 1) -> bool:
	if count <= 0:
		return true
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return false
	if bool(meta.get("auto_bank", false)):
		return false
	var stackable: bool = bool(meta.get("stackable", false))
	var max_stack: int = maxi(1, int(meta.get("max_stack", 1)))
	return _capacity_for(item_id, stackable, max_stack) >= count


func _capacity_for(item_id: String, stackable: bool, max_stack: int) -> int:
	var room := 0
	for i in slots.size():
		var entry = slots[i]
		if entry == null:
			room += max_stack if stackable else 1
		elif entry is Dictionary and str((entry as Dictionary).get("id", "")) == item_id:
			if stackable:
				room += maxi(0, max_stack - int((entry as Dictionary).get("count", 0)))
	return room


# ---------------------------------------------------------------------------
# Mutations
# ---------------------------------------------------------------------------

## Adds up to `count` units. Returns the leftover that did not fit (0 = all added).
func add_item(item_id: String, count: int = 1) -> int:
	if count <= 0:
		return 0
	var meta: Dictionary = ItemDatabase.get_item(item_id)
	if meta.is_empty():
		return count
	if bool(meta.get("auto_bank", false)):
		# Currency is banked directly by the pickup flow; it never occupies a slot.
		return count
	var stackable: bool = bool(meta.get("stackable", false))
	var max_stack: int = maxi(1, int(meta.get("max_stack", 1)))
	var remaining := count
	var changed_any := false

	# Pass 1: top up existing stacks of the same item.
	if stackable:
		for i in slots.size():
			if remaining <= 0:
				break
			var entry = slots[i]
			if entry is Dictionary and str((entry as Dictionary).get("id", "")) == item_id:
				var have := int((entry as Dictionary).get("count", 0))
				if have < max_stack:
					var add_n: int = mini(max_stack - have, remaining)
					(entry as Dictionary)["count"] = have + add_n
					remaining -= add_n
					changed_any = true
					slot_changed.emit(i, get_slot(i))

	# Pass 2: fill empty slots.
	for i in slots.size():
		if remaining <= 0:
			break
		if slots[i] == null:
			var put_n: int = mini(max_stack, remaining) if stackable else 1
			if put_n <= 0:
				break
			slots[i] = {"id": item_id, "count": put_n}
			remaining -= put_n
			changed_any = true
			slot_changed.emit(i, get_slot(i))

	if changed_any:
		changed.emit()
	return remaining


## Removes up to `count` units of `item_id` across all slots. Returns how many were removed.
func remove_item(item_id: String, count: int = 1) -> int:
	if count <= 0 or item_id == "":
		return 0
	var remaining := count
	var removed_total := 0
	var changed_any := false
	for i in slots.size():
		if remaining <= 0:
			break
		var entry = slots[i]
		if not (entry is Dictionary):
			continue
		if str((entry as Dictionary).get("id", "")) != item_id:
			continue
		var have := int((entry as Dictionary).get("count", 0))
		if have <= 0:
			slots[i] = null
			changed_any = true
			slot_changed.emit(i, {})
			continue
		var take: int = mini(have, remaining)
		have -= take
		remaining -= take
		removed_total += take
		changed_any = true
		if have <= 0:
			slots[i] = null
		else:
			(entry as Dictionary)["count"] = have
		slot_changed.emit(i, get_slot(i))
	if changed_any:
		changed.emit()
	return removed_total


## Removes from one slot. `count < 0` removes the whole stack.
## Returns the removed entry `{id, count}` or {} when nothing was removed.
func remove_from_slot(index: int, count: int = -1) -> Dictionary:
	if not _is_valid_index(index):
		return {}
	var entry = slots[index]
	if not (entry is Dictionary):
		return {}
	var item_id := str((entry as Dictionary).get("id", ""))
	var have := int((entry as Dictionary).get("count", 0))
	if item_id == "" or have <= 0:
		slots[index] = null
		return {}
	var take: int = have if count < 0 else mini(have, count)
	if take <= 0:
		return {}
	var removed := {"id": item_id, "count": take}
	if take >= have:
		slots[index] = null
	else:
		(entry as Dictionary)["count"] = have - take
	slot_changed.emit(index, get_slot(index))
	changed.emit()
	return removed


# ---------------------------------------------------------------------------
# Serialization (JSON-safe)
# ---------------------------------------------------------------------------

## JSON-safe deep copy: 4 entries, each `{id: String, count: int}` or null.
func to_array() -> Array:
	var out: Array = []
	for i in slots.size():
		var entry = slots[i]
		if entry is Dictionary and not (entry as Dictionary).is_empty():
			out.append({
				"id": str((entry as Dictionary).get("id", "")),
				"count": int((entry as Dictionary).get("count", 0)),
			})
		else:
			out.append(null)
	return out


## Replaces the inventory contents from a saved array (JSON numbers are coerced).
## Slot positions are preserved; unknown / auto-bank / malformed entries are skipped,
## non-stackable counts collapse to 1 and oversized stacks are clamped to max_stack.
func from_array(data: Array) -> void:
	var new_slots: Array = [null, null, null, null]
	for i in mini(data.size(), new_slots.size()):
		var raw = data[i]
		if not (raw is Dictionary):
			continue
		var d: Dictionary = raw
		var item_id := str(d.get("id", ""))
		if item_id == "":
			continue
		var meta: Dictionary = ItemDatabase.get_item(item_id)
		if meta.is_empty() or bool(meta.get("auto_bank", false)):
			continue
		var count := int(d.get("count", 1))
		if count <= 0:
			continue
		var stackable: bool = bool(meta.get("stackable", false))
		var max_stack: int = maxi(1, int(meta.get("max_stack", 1)))
		if not stackable:
			count = 1
		else:
			count = mini(count, max_stack)
		new_slots[i] = {"id": item_id, "count": count}
	slots = new_slots
	for i in slots.size():
		slot_changed.emit(i, get_slot(i))
	changed.emit()


func clear() -> void:
	slots = [null, null, null, null]
	for i in slots.size():
		slot_changed.emit(i, {})
	changed.emit()
