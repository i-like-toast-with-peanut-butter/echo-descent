extends SceneTree
## Standalone `--check-only` probe. Project-wide validation happens in
## tests/test_runner.tscn (autoloads are unavailable in standalone script mode).
func _init() -> void:
	quit(0)
