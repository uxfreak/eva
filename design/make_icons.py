#!/usr/bin/env python3
"""App icon export frames: one frame per pixel size, transparent, named icon_<px>."""
import json
from keycap import icon
PX = [16, 32, 64, 128, 256, 512, 1024]
nodes = [{"name": f"icon_{p}", "width": p, "height": p, "stack": [icon("Signal", "Idle", p, name=f"art_{p}")],
          "x": sum(PX[:i]) + 40 * i, "y": 0} for i, p in enumerate(PX)]
print(json.dumps({"nodes": nodes}))
