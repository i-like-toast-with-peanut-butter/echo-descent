"""Build the full Echo Descent art pack (headless Blender 4.2).

Usage:
  blender -b --factory-startup -P tools/art/build_all.py
  blender -b --factory-startup -P tools/art/build_all.py -- operator enemies
  blender -b --factory-startup -P tools/art/build_all.py -- --list

Modules: operator, operator_variants, enemies, listener, watcher, gloam, facility, hub, hub_round, heroes, fp_hand, items (each exposes build() -> {asset_id: stats}).
"""
import importlib
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

from lib_art import merge_manifest  # noqa: E402

MODULES = ["operator", "operator_variants", "enemies", "listener", "watcher", "gloam", "facility", "hub", "hub_round", "heroes", "fp_hand", "items"]


def main():
    argv = sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else []
    if "--list" in args:
        print("modules:", ", ".join(MODULES))
        return
    selected = [a for a in args if not a.startswith("-")] or MODULES
    all_stats = {}
    for mod_name in selected:
        mod = importlib.import_module(f"assets_{mod_name}")
        t0 = time.time()
        stats = mod.build()
        all_stats.update(stats)
        dt = time.time() - t0
        tris = sum(s["tris"] for s in stats.values())
        kb = sum(s["size_bytes"] for s in stats.values()) / 1024.0
        print(f"[build_all] {mod_name}: {len(stats)} assets, {tris} tris, {kb:.0f} KB, {dt:.1f}s")
    merge_manifest(all_stats)
    total_tris = sum(s["tris"] for s in all_stats.values())
    total_kb = sum(s["size_bytes"] for s in all_stats.values()) / 1024.0
    print(f"[build_all] DONE {len(all_stats)} assets this run, {total_tris} tris, {total_kb:.0f} KB")


if __name__ == "__main__":
    main()
