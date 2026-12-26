"""Generate the Echo Descent UI icon set (own designs, 64x64 viewBox, muted bunker palette).

Run:  blender -b --factory-startup -P tools/art/build_icons.py   (or any Python 3)
Writes assets/icons/icon_*.svg. Palette: bone line #d8d2c0, steel #7c7f74, amber #c8923a,
rust #a85c34, moss #8fa05f, dim teal #7fa392, near-black #1b1d1a.
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.abspath(os.path.join(HERE, "..", "..", "assets", "icons"))

BONE = "#d8d2c0"
STEEL = "#7c7f74"
AMBER = "#c8923a"
RUST = "#a85c34"
MOSS = "#8fa05f"
TEAL = "#7fa392"
DARK = "#1b1d1a"


def wrap(body, extra=""):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64" '
        'fill="none" stroke-linecap="round" stroke-linejoin="round">\n'
        f"{body.strip()}\n</svg>\n"
    )


def g(content, stroke=BONE, width=2.6, fill="none", extra=""):
    return f'  <g stroke="{stroke}" stroke-width="{width}" fill="{fill}" {extra}>\n{content}\n  </g>'


ICONS = {}

# 1 terminal: old CRT kiosk
ICONS["icon_terminal"] = wrap(
    g(f'<rect x="9" y="9" width="46" height="32" rx="4" fill="{DARK}"/>'
      f'<rect x="15" y="14" width="34" height="22" rx="2" stroke="{TEAL}"/>'
      f'<path d="M19 20h18M19 25h12M19 30h20" stroke="{TEAL}" stroke-width="2.2"/>'
      f'<path d="M26 41v7M38 41v7M18 53h28v-5H18z"/>'
      f'<circle cx="47" cy="37" r="1.8" fill="{AMBER}" stroke="none"/>'
      f'<path d="M14 15l3 3M14 18l3-3" stroke="{RUST}" stroke-width="1.6"/>')
)

# 2 mic: calibration microphone
ICONS["icon_mic"] = wrap(
    g(f'<rect x="24" y="7" width="16" height="26" rx="8" fill="{DARK}"/>'
      f'<path d="M24 16h16M24 22h16M24 28h16" stroke="{STEEL}" stroke-width="2"/>'
      f'<path d="M17 28v3a15 15 0 0 0 30 0v-3"/>'
      f'<path d="M32 46v9M22 56h20"/>'
      f'<circle cx="32" cy="14" r="1.6" fill="{AMBER}" stroke="none"/>')
)

# 3 locker: suit & visor locker
ICONS["icon_locker"] = wrap(
    g(f'<rect x="16" y="1" width="32" height="1" rx="0" stroke="none"/>'  # keep structure simple
      f'<rect x="17" y="6" width="30" height="52" rx="2" fill="{DARK}"/>'
      f'<path d="M32 6v52M44 8v48"/>'
      f'<path d="M21 13h7M21 17h7M21 21h7M36 13h4M36 17h4M36 21h4" stroke="{STEEL}" stroke-width="1.8"/>'
      f'<path d="M27 32v8M37 32v8" stroke="{AMBER}"/>'
      f'<path d="M17 54c4-3 8-1 12-4 3-2 8 1 18-2" stroke="{MOSS}" stroke-width="2.2"/>')
)

# 4 meta: meta-progression (hex core chip with rising pips)
ICONS["icon_meta"] = wrap(
    g(f'<path d="M32 6l20 11v22L32 50 12 39V17z" fill="{DARK}"/>'
      f'<path d="M32 15l11 6v13l-11 6-11-6V21z" stroke="{AMBER}"/>'
      f'<path d="M32 22v10M27 27l5-5 5 5" stroke="{AMBER}"/>'
      f'<path d="M22 55h6M29 55h6M36 55h6" stroke="{MOSS}"/>'
      f'<circle cx="32" cy="40" r="1.6" fill="{RUST}" stroke="none"/>')
)

# 5 manual: field manual / bestiary
ICONS["icon_manual"] = wrap(
    g(f'<path d="M32 14c-6-4-13-4-21-2v38c8-2 15-1 21 3 6-4 13-5 21-3V12c-8-2-15-2-21 2z" fill="{DARK}"/>'
      f'<path d="M32 14v39"/>'
      f'<path d="M16 21h11M16 27h11M16 33h8M37 21h11M37 27h11M37 33h8" stroke="{STEEL}" stroke-width="2"/>'
      f'<path d="M43 9v14l-3-3-3 3V9" stroke="{RUST}"/>'
      f'<path d="M24 40c3-2 5-2 8 0" stroke="{MOSS}" stroke-width="2"/>')
)

# 6 elevator: freight lift
ICONS["icon_elevator"] = wrap(
    g(f'<path d="M8 56V10h48v46" fill="{DARK}"/>'
      f'<path d="M20 14h24v36H20z" fill="{DARK}"/>'
      f'<path d="M32 14v36"/>'
      f'<path d="M26 22l6-5 6 5M26 30l6 5 6-5" stroke="{AMBER}"/>'
      f'<path d="M12 52l6-6 6 6 6-6 6 6 6-6 6 6 6-6" stroke="{STEEL}" stroke-width="2"/>')
)

# 7 host: host game (radio mast + broadcast arcs)
ICONS["icon_host"] = wrap(
    g(f'<path d="M32 30L20 56h24z" fill="{DARK}"/>'
      f'<path d="M32 30V8"/>'
      f'<path d="M22 18a14 14 0 0 1 0-10M42 18a14 14 0 0 0 0-10" stroke="{AMBER}"/>'
      f'<path d="M16 24a22 22 0 0 1 0-19M48 24a22 22 0 0 0 0-19" stroke="{STEEL}" stroke-width="2"/>'
      f'<circle cx="32" cy="8" r="3" fill="{AMBER}"/>'
      f'<path d="M26 44h12" stroke="{MOSS}"/>')
)

# 8 vending: old supply dispatcher
ICONS["icon_vending"] = wrap(
    g(f'<rect x="15" y="6" width="34" height="52" rx="2" fill="{DARK}"/>'
      f'<rect x="20" y="12" width="19" height="10" rx="1" stroke="{AMBER}"/>'
      f'<path d="M20 27h19v19H20z" stroke="{STEEL}"/>'
      f'<path d="M20 36h19"/>'
      f'<path d="M24 31v3M30 31v3M35 31v3M25 40h2M31 40h2M35 40h2" stroke="{TEAL}" stroke-width="2"/>'
      f'<path d="M42 13h3v7h-3M42 25h3v4h-3M42 32h3v4h-3" stroke="{STEEL}" stroke-width="1.8"/>'
      f'<rect x="21" y="49" width="17" height="5" rx="1" stroke="{RUST}" stroke-width="2"/>')
)

# 9 ready: ready check (worn token + tick)
ICONS["icon_ready"] = wrap(
    g(f'<rect x="10" y="10" width="44" height="44" rx="8" fill="{DARK}"/>'
      f'<path d="M19 33l9 9 17-20" stroke="{MOSS}" stroke-width="5"/>'
      f'<path d="M13 20h5M13 25h3M46 44h5M43 49h8" stroke="{STEEL}" stroke-width="1.8"/>')
)

# 10 override: host override key
ICONS["icon_override"] = wrap(
    g(f'<circle cx="21" cy="22" r="10" fill="{DARK}"/>'
      f'<circle cx="21" cy="22" r="3.5" stroke="{AMBER}"/>'
      f'<path d="M28 29l21 21M43 44l6-6M49 50l5-5" stroke="{AMBER}"/>'
      f'<path d="M44 9l10 17H34z" stroke="{RUST}" stroke-width="2.2"/>'
      f'<path d="M44 17v4M44 24v1.5" stroke="{RUST}" stroke-width="2.2"/>')
)

# 11 warning: hazard triangle
ICONS["icon_warning"] = wrap(
    g(f'<path d="M32 7L58 53H6z" fill="{DARK}"/>'
      f'<path d="M32 22v15" stroke="{AMBER}" stroke-width="4.2"/>'
      f'<circle cx="32" cy="45" r="2.8" fill="{AMBER}" stroke="none"/>'
      f'<path d="M12 49l5-3M50 47l4 3" stroke="{RUST}" stroke-width="2"/>')
)

# 12 radio: walkie talkie + waves
ICONS["icon_radio"] = wrap(
    g(f'<rect x="16" y="20" width="22" height="36" rx="3" fill="{DARK}"/>'
      f'<path d="M24 20V9" stroke="{STEEL}" stroke-width="3"/>'
      f'<path d="M22 27h10M22 31h10M22 35h10" stroke="{STEEL}" stroke-width="1.8"/>'
      f'<circle cx="33" cy="42" r="2" fill="{AMBER}" stroke="none"/>'
      f'<path d="M18 48h18" stroke="{MOSS}" stroke-width="2"/>'
      f'<path d="M44 22a11 11 0 0 1 0 12M50 17a19 19 0 0 1 0 22" stroke="{AMBER}" stroke-width="2.2"/>')
)

# 13 battery: cell with charge bars
ICONS["icon_battery"] = wrap(
    g(f'<rect x="18" y="12" width="28" height="44" rx="4" fill="{DARK}"/>'
      f'<path d="M26 12V8h12v4"/>'
      f'<rect x="23" y="22" width="18" height="7" rx="1.5" fill="{AMBER}" stroke="none"/>'
      f'<rect x="23" y="33" width="18" height="7" rx="1.5" fill="{AMBER}" stroke="none"/>'
      f'<rect x="23" y="44" width="18" height="7" rx="1.5" stroke="{STEEL}" stroke-width="2"/>'
      f'<path d="M33 26l-4 7h5l-3 6" stroke="{DARK}" stroke-width="2.2"/>')
)

# 14 health: med kit cross
ICONS["icon_health"] = wrap(
    g(f'<rect x="10" y="16" width="44" height="36" rx="5" fill="{DARK}"/>'
      f'<path d="M25 16v-4h14v4"/>'
      f'<path d="M32 24v20M22 34h20" stroke="{RUST}" stroke-width="6"/>'
      f'<path d="M15 46c2-2 5-2 7 0" stroke="{MOSS}" stroke-width="2"/>')
)

# 15 stamina: running boot
ICONS["icon_stamina"] = wrap(
    g(f'<path d="M25 8l-3 20c-1 4 1 6 3 8l10 10c3 3 7 4 12 4h9v-8l-9-3-6-8-4-9 2-14z" fill="{DARK}"/>'
      f'<path d="M23 44h29" stroke="{STEEL}"/>'
      f'<path d="M11 20h8M8 28h9M13 36h6" stroke="{AMBER}" stroke-width="2.4"/>'
      f'<path d="M28 24l8 3" stroke="{MOSS}" stroke-width="2.2"/>')
)

# 16 power: power cell lightning
ICONS["icon_power"] = wrap(
    g(f'<path d="M24 8h16v6h-4v7H28v-7h-4z" fill="{DARK}"/>'
      f'<rect x="20" y="21" width="24" height="32" rx="3" fill="{DARK}"/>'
      f'<path d="M37 25l-11 15h7l-4 10 12-16h-7z" fill="{AMBER}" stroke="{AMBER}"/>'
      f'<path d="M28 53h8" stroke="{STEEL}"/>'
      f'<path d="M24 47v3M40 27v3" stroke="{MOSS}" stroke-width="2"/>')
)

# 17 research: data shard
ICONS["icon_research"] = wrap(
    g(f'<path d="M32 5l11 12-4 25H25L21 17z" fill="{DARK}"/>'
      f'<path d="M32 16l5 7-2 11h-6l-2-11z" stroke="{TEAL}"/>'
      f'<path d="M25 42l-7 10h28l-7-10" fill="{DARK}"/>'
      f'<path d="M27 48h10" stroke="{AMBER}"/>'
      f'<path d="M14 22l4 2M50 22l-4 2M13 37l5 1M51 37l-5 1" stroke="{MOSS}" stroke-width="2"/>'
      f'<circle cx="32" cy="7" r="1.8" fill="{TEAL}" stroke="none"/>')
)

# 18 scrap: gear + plate
ICONS["icon_scrap"] = wrap(
    g(f'<circle cx="27" cy="27" r="10" fill="{DARK}"/>'
      f'<circle cx="27" cy="27" r="3.5" stroke="{AMBER}"/>'
      f'<path d="M27 11v5M27 38v5M11 27h5M38 27h5M16 16l3.5 3.5M34.5 34.5L38 38M38 16l-3.5 3.5M19.5 34.5L16 38" stroke="{STEEL}" stroke-width="2.4"/>'
      f'<path d="M34 44l17-8 5 9-18 8z" fill="{DARK}" stroke="{RUST}"/>'
      f'<path d="M12 49h14l-3 7H13z" stroke="{RUST}" stroke-width="2.2"/>')
)

# 19 core: Core Data
ICONS["icon_core"] = wrap(
    g(f'<path d="M32 5l23 13v28L32 59 9 46V18z" fill="{DARK}"/>'
      f'<path d="M32 15l14 8v17l-14 8-14-8V23z" stroke="{AMBER}" stroke-width="2.2"/>'
      f'<path d="M32 22l8 5v10l-8 5-8-5V27z" fill="{AMBER}" stroke="none"/>'
      f'<path d="M32 6v8M32 50v8M10 18l9 5M45 41l9 5M54 18l-9 5M19 41l-9 5" stroke="{STEEL}" stroke-width="2"/>')
)

# 20 skull: death / enemy
ICONS["icon_skull"] = wrap(
    g(f'<path d="M32 7c-12 0-20 8-20 20 0 8 4 12 8 15v9h24v-9c4-3 8-7 8-15 0-12-8-20-20-20z" fill="{DARK}"/>'
      f'<ellipse cx="23" cy="30" rx="5.5" ry="6.5" fill="{AMBER}" stroke="none"/>'
      f'<ellipse cx="41" cy="30" rx="5.5" ry="6.5" fill="{AMBER}" stroke="none"/>'
      f'<path d="M32 36v7M27 51v-6M37 51v-6" stroke="{STEEL}"/>'
      f'<path d="M15 14c5-4 10-5 15-4" stroke="{MOSS}" stroke-width="2.4"/>'
      f'<path d="M43 16l3 5-3 3" stroke="{RUST}" stroke-width="2"/>')
)

# 21 eye: lurker / observation
ICONS["icon_eye"] = wrap(
    g(f'<path d="M5 32c8-13 17-18 27-18s19 5 27 18c-8 13-17 18-27 18S13 45 5 32z" fill="{DARK}"/>'
      f'<circle cx="32" cy="32" r="10" stroke="{MOSS}"/>'
      f'<ellipse cx="32" cy="32" rx="3.2" ry="8" fill="{AMBER}" stroke="none"/>'
      f'<path d="M32 28v8" stroke="{DARK}" stroke-width="2"/>'
      f'<path d="M12 22l3 3M52 22l-3 3M12 42l3-3M52 42l-3-3" stroke="{STEEL}" stroke-width="2"/>')
)

# 22 footer logo: Echo Descent mark (descending shaft chevrons + echo arc)
ICONS["icon_footer_logo"] = wrap(
    g(f'<rect x="4" y="4" width="56" height="56" rx="6" fill="{DARK}" stroke="{STEEL}" stroke-width="2.4"/>'
      f'<path d="M14 20l18 10 18-10" stroke="{BONE}" stroke-width="3.6"/>'
      f'<path d="M16 31l16 9 16-9" stroke="{AMBER}" stroke-width="3.6"/>'
      f'<path d="M20 42l12 6 12-6" stroke="{RUST}" stroke-width="3.2"/>'
      f'<path d="M23 52l9 4 9-4" stroke="{MOSS}" stroke-width="2.6"/>'
      f'<path d="M8 30a24 24 0 0 1 0 12M56 30a24 24 0 0 0 0 12" stroke="{STEEL}" stroke-width="2"/>')
)


def main():
    os.makedirs(OUT, exist_ok=True)
    total = 0
    for name, svg in ICONS.items():
        p = os.path.join(OUT, name + ".svg")
        with open(p, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(svg)
        total += len(svg)
    print(f"[icons] wrote {len(ICONS)} icons, {total // 1024} KB")


if __name__ == "__main__":
    main()
