#!/usr/bin/env python3
"""Builds Semperine/Ura/ura-assets.json from an Ura folder (the extension's layout): the
panel's CSS, its three Inter faces and every logo, inlined so the panel loads nothing.

    python3 scripts/ura-assets.py ~/Downloads/Ura
"""
import base64, json, pathlib, sys

src = pathlib.Path(sys.argv[1]).expanduser()
out = pathlib.Path(__file__).resolve().parent.parent / "Semperine" / "Ura" / "ura-assets.json"
b64 = lambda p: base64.b64encode(p.read_bytes()).decode()
assets = {
    "css": (src / "src" / "panel.css").read_text(),
    "fonts": {w: b64(src / "fonts" / f"inter-{w}.woff2") for w in ("400", "500", "600")},
    "images": {
        str(p.relative_to(src)): "data:image/png;base64," + b64(p)
        for p in sorted((src / "icons").rglob("*.png"))
    },
}
out.write_text(json.dumps(assets, separators=(",", ":")))
print(f"{out}: {len(assets['images'])} images, {out.stat().st_size // 1024} KB")
