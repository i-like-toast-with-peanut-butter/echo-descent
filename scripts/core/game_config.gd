class_name GameConfig
extends RefCounted
## Shared constants for Echo Descent. Owned by the Lead Orchestrator.

const GAME_NAME := "Echo Descent"
const VERSION := "1.0.0"
const MAX_PLAYERS := 8
const DEFAULT_PORT := 8910
const VOIP_SAMPLE_RATE := 16000
const VOIP_FRAME_SAMPLES := 320          # 20 ms @ 16 kHz -> 640 bytes PCM16 mono
const RPC_CHUNK_BYTES := 16384
const VOIP_MAX_DISTANCE := 24.0
const MIMIC_HEARING_RANGE := 24.0
const SAVE_SLOTS: Array[int] = [1, 2, 3]

# Collision layer/mask bit weights (see ROADMAP §3.4).
const COLLISION_WORLD := 1
const COLLISION_INTERACT := 2
const COLLISION_PLAYER := 4
const COLLISION_ENEMY := 8
const COLLISION_DOOR := 16
const LAYER_MASK_WORLD := 1
const LAYER_MASK_INTERACT := 2
const LAYER_MASK_PLAYER := 4
const LAYER_MASK_ENEMY := 8
const LAYER_MASK_DOOR := 16

const PLAYER_WALK_SPEED := 4.0
const PLAYER_SPRINT_SPEED := 6.4
const PLAYER_CROUCH_SPEED := 2.2


static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"
